//! The result of an evaluation run, as the screen shows it: scores, a confusion matrix, curves and the samples a
//! model got wrong. The runtime writes the whole result as one JSON file in the run's folder; only a bounded part
//! of it is sent on, and the part that is not understood is left out rather than guessed.

use std::collections::BTreeMap;
use std::path::Path;

use serde::Serialize;
use serde_json::Value;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;

use crate::App;

type Reply<T> = Result<T, AppError>;

/// A result file larger than this is refused (an evaluation of a large dataset stores one record per sample).
const MAX_FILE_BYTES: u64 = 64 << 20;
const MAX_SAMPLES: usize = 300;
const MAX_CURVE_POINTS: usize = 400;

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ClassScore {
    pub name: String,
    #[ts(type = "number")]
    pub support: u64,
    /// precision, recall, f1, ap... whichever the task has.
    #[ts(type = "Record<string, number>")]
    pub scores: BTreeMap<String, f64>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Confusion {
    pub labels: Vec<String>,
    /// Rows are the true class, columns the predicted one.
    #[ts(type = "Array<Array<number>>")]
    pub matrix: Vec<Vec<u64>>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Curve {
    pub name: String,
    /// (recall, precision), thinned to a bounded number of points.
    pub points: Vec<(f64, f64)>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Outcome {
    #[ts(type = "number")]
    pub id: u64,
    pub truth: String,
    pub predicted: String,
    pub confidence: f64,
    pub correct: bool,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct EvaluationReport {
    pub task: String,
    pub split: String,
    #[ts(type = "number")]
    pub evaluated: u64,
    #[ts(type = "number")]
    pub skipped: u64,
    pub seconds: f64,
    /// accuracy, f1, mAP... by name.
    #[ts(type = "Record<string, number>")]
    pub metrics: BTreeMap<String, f64>,
    pub notes: Vec<String>,
    pub classes: Vec<ClassScore>,
    pub confusion: Option<Confusion>,
    pub curves: Vec<Curve>,
    /// How many predictions fell in each confidence tenth, for the correct ones and the wrong ones.
    #[ts(type = "Array<number>")]
    pub confidence_correct: Vec<u64>,
    #[ts(type = "Array<number>")]
    pub confidence_wrong: Vec<u64>,
    /// The wrong predictions, most confident first, up to a limit.
    pub mistakes: Vec<Outcome>,
    #[ts(type = "number")]
    pub mistake_count: u64,
}

fn text(v: &Value, key: &str) -> String {
    v.get(key).and_then(Value::as_str).unwrap_or("").to_string()
}

fn numbers(v: &Value) -> BTreeMap<String, f64> {
    v.as_object()
        .map(|m| {
            m.iter()
                .filter_map(|(k, x)| x.as_f64().filter(|f| f.is_finite()).map(|f| (k.clone(), f)))
                .collect()
        })
        .unwrap_or_default()
}

fn counts(v: Option<&Value>) -> Vec<u64> {
    v.and_then(Value::as_array)
        .map(|a| a.iter().map(|x| x.as_u64().unwrap_or(0)).collect())
        .unwrap_or_default()
}

/// The screen's report from the runtime's result document.
pub(crate) fn report_from(doc: &Value) -> EvaluationReport {
    let classes = doc
        .get("classes")
        .and_then(Value::as_array)
        .map(|all| {
            all.iter()
                .map(|c| {
                    let mut scores = numbers(c);
                    let support = scores.remove("support").map(|s| s as u64).unwrap_or(0);
                    ClassScore {
                        name: text(c, "name"),
                        support,
                        scores,
                    }
                })
                .collect()
        })
        .unwrap_or_default();
    let confusion = doc.get("confusion").and_then(|c| {
        let labels: Vec<String> = c
            .get("labels")?
            .as_array()?
            .iter()
            .map(|l| l.as_str().unwrap_or("").to_string())
            .collect();
        let matrix: Vec<Vec<u64>> = c
            .get("matrix")?
            .as_array()?
            .iter()
            .map(|r| counts(Some(r)))
            .collect();
        // Only a square matrix that matches its labels is a confusion matrix.
        (matrix.len() == labels.len() && matrix.iter().all(|r| r.len() == labels.len()))
            .then_some(Confusion { labels, matrix })
    });
    let curves = doc
        .get("pr_curves")
        .and_then(Value::as_array)
        .map(|all| {
            all.iter()
                .map(|c| {
                    let points: Vec<(f64, f64)> = c
                        .get("points")
                        .and_then(Value::as_array)
                        .map(|p| {
                            p.iter()
                                .filter_map(|pt| Some((pt.get(0)?.as_f64()?, pt.get(1)?.as_f64()?)))
                                .collect()
                        })
                        .unwrap_or_default();
                    let step = points.len().div_ceil(MAX_CURVE_POINTS).max(1);
                    let thinned = points.iter().copied().step_by(step).collect();
                    Curve {
                        name: text(c, "name"),
                        points: thinned,
                    }
                })
                .collect()
        })
        .unwrap_or_default();
    let mut wrong: Vec<Outcome> = doc
        .get("samples")
        .and_then(Value::as_array)
        .map(|all| {
            all.iter()
                .filter(|s| s.get("correct").and_then(Value::as_bool) == Some(false))
                .map(|s| Outcome {
                    id: s.get("id").and_then(Value::as_u64).unwrap_or(0),
                    truth: text(s, "truth"),
                    predicted: text(s, "predicted"),
                    confidence: s.get("confidence").and_then(Value::as_f64).unwrap_or(0.0),
                    correct: false,
                })
                .collect()
        })
        .unwrap_or_default();
    let mistake_count = wrong.len() as u64;
    wrong.sort_by(|a, b| b.confidence.total_cmp(&a.confidence));
    wrong.truncate(MAX_SAMPLES);
    EvaluationReport {
        task: text(doc, "task"),
        split: text(doc, "split"),
        evaluated: doc.get("evaluated").and_then(Value::as_u64).unwrap_or(0),
        skipped: doc.get("skipped").and_then(Value::as_u64).unwrap_or(0),
        seconds: doc.get("duration_s").and_then(Value::as_f64).unwrap_or(0.0),
        metrics: numbers(doc.get("metrics").unwrap_or(&Value::Null)),
        notes: doc
            .get("notes")
            .and_then(Value::as_array)
            .map(|n| {
                n.iter()
                    .filter_map(|s| s.as_str().map(String::from))
                    .collect()
            })
            .unwrap_or_default(),
        classes,
        confusion,
        curves,
        confidence_correct: counts(doc.get("confidence").and_then(|c| c.get("correct"))),
        confidence_wrong: counts(doc.get("confidence").and_then(|c| c.get("wrong"))),
        mistakes: wrong,
        mistake_count,
    }
}

/// Reads the result a finished evaluation run wrote. Only a file inside the project is read.
pub(crate) async fn report_for(core: &studio_core::Core, run_id: &str) -> Reply<EvaluationReport> {
    let run = core.runs.get(run_id).await?;
    if run.kind != "evaluate" || run.status != "completed" {
        return Err(AppError::invalid(
            "Only a finished evaluation has a result.",
        ));
    }
    let output = run
        .output
        .ok_or_else(|| AppError::invalid("That evaluation wrote no result."))?;
    let project = core.projects.get(&run.project_id).await?;
    let file = crate::access::canonical(Path::new(&output));
    if !file.starts_with(crate::access::canonical(Path::new(&project.root_path))) {
        return Err(AppError::invalid("That result is not inside the project."));
    }
    let size = std::fs::metadata(&file)
        .map_err(|e| {
            AppError::new(ErrorCode::NotFound, "The result file is missing.").with_details(e)
        })?
        .len();
    if size > MAX_FILE_BYTES {
        return Err(AppError::invalid("That result file is too large to show."));
    }
    let text = std::fs::read_to_string(&file).map_err(|e| {
        AppError::new(ErrorCode::Io, "The result file cannot be read.").with_details(e)
    })?;
    let doc: Value = serde_json::from_str(&text).map_err(|e| {
        AppError::new(ErrorCode::Internal, "The result file is not readable.").with_details(e)
    })?;
    Ok(report_from(&doc))
}

pub async fn evaluation_report(app: &App, run_id: String) -> Reply<EvaluationReport> {
    let state = app.state();
    report_for(&state.core, &run_id).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn doc() -> Value {
        json!({
            "task": "classification", "split": "val", "evaluated": 36, "skipped": 2, "duration_s": 0.16, "notes": ["by position"],
            "metrics": {"accuracy": 0.9, "f1": 0.88, "weird": null, "bad": "x"},
            "classes": [{"name": "red", "support": 12, "precision": 1.0, "recall": 0.9, "f1": 0.95, "ap": 0.99},
                        {"name": "blue", "support": 24, "precision": 0.8, "recall": 1.0}],
            "confusion": {"labels": ["red", "blue"], "matrix": [[11, 1], [0, 24]]},
            "pr_curves": [{"name": "red", "points": [[0.1, 1.0], [0.5, 0.9], [1.0, 0.8]]}],
            "confidence": {"correct": [0, 1, 2], "wrong": [1, 0, 0]},
            "samples": [{"id": 1, "truth": "red", "predicted": "blue", "confidence": 0.6, "correct": false},
                        {"id": 2, "truth": "red", "predicted": "red", "confidence": 0.9, "correct": true},
                        {"id": 3, "truth": "blue", "predicted": "red", "confidence": 0.95, "correct": false}]
        })
    }

    #[test]
    fn a_result_is_read_into_scores_a_matrix_curves_and_mistakes() {
        let r = report_from(&doc());
        assert_eq!(
            (r.task.as_str(), r.split.as_str(), r.evaluated, r.skipped),
            ("classification", "val", 36, 2)
        );
        assert_eq!(r.metrics.len(), 2, "only numbers are metrics");
        assert_eq!(r.metrics["accuracy"], 0.9);
        assert_eq!(r.classes[0].support, 12);
        assert_eq!(r.classes[0].scores["recall"], 0.9);
        assert!(!r.classes[0].scores.contains_key("support"));
        assert_eq!(
            r.classes[1].scores.len(),
            2,
            "a class has the scores it has"
        );
        assert_eq!(
            r.confusion.as_ref().unwrap().matrix,
            vec![vec![11, 1], vec![0, 24]]
        );
        assert_eq!(r.curves[0].points.len(), 3);
        assert_eq!(
            (r.confidence_correct.clone(), r.confidence_wrong.clone()),
            (vec![0, 1, 2], vec![1, 0, 0])
        );
        assert_eq!(r.mistake_count, 2);
        assert_eq!(
            r.mistakes.iter().map(|m| m.id).collect::<Vec<_>>(),
            vec![3, 1],
            "most confident mistakes first"
        );
        assert_eq!(r.notes, vec!["by position"]);
    }

    #[test]
    fn a_matrix_that_does_not_fit_its_labels_is_left_out_and_odd_parts_do_not_break_the_rest() {
        let mut d = doc();
        d["confusion"]["matrix"] = json!([[1, 2, 3], [4, 5, 6]]);
        assert!(report_from(&d).confusion.is_none());
        let empty = report_from(&json!({}));
        assert_eq!(
            (
                empty.evaluated,
                empty.classes.len(),
                empty.mistakes.len(),
                empty.confusion.is_none()
            ),
            (0, 0, 0, true)
        );
        let odd = report_from(
            &json!({"classes": [5, {"name": 1}], "samples": [7, {"correct": false}], "pr_curves": [{"points": [[1], "x", [0.5, 0.5]]}]}),
        );
        assert_eq!(odd.classes.len(), 2);
        assert_eq!(odd.mistake_count, 1);
        assert_eq!(odd.curves[0].points, vec![(0.5, 0.5)]);
    }

    #[test]
    fn long_curves_and_many_mistakes_are_cut_for_the_screen_but_the_count_is_true() {
        let points: Vec<Value> = (0..5000).map(|i| json!([i as f64 / 5000.0, 1.0])).collect();
        let samples: Vec<Value> = (0..1000).map(|i| json!({"id": i, "truth": "a", "predicted": "b", "confidence": i as f64 / 1000.0, "correct": false})).collect();
        let r = report_from(
            &json!({"pr_curves": [{"name": "a", "points": points}], "samples": samples}),
        );
        assert!(r.curves[0].points.len() <= MAX_CURVE_POINTS && r.curves[0].points.len() > 100);
        assert_eq!((r.mistakes.len(), r.mistake_count), (MAX_SAMPLES, 1000));
        assert_eq!(r.mistakes[0].id, 999);
    }

    #[tokio::test]
    async fn only_a_finished_evaluation_with_a_result_inside_the_project_is_read() {
        let dir = tempfile::tempdir().unwrap();
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = std::path::PathBuf::from(&project.root_path);
        let make = |id: &'static str, kind: &'static str| {
            let (core, pid) = (core.clone(), project.id.clone());
            async move {
                core.runs
                    .create(studio_core::NewRun {
                        id,
                        project_id: &pid,
                        kind,
                        name: id,
                        config: &json!({}),
                        resumed_from: None,
                    })
                    .await
                    .unwrap();
            }
        };
        let result = root.join("runs/e1/result.json");
        std::fs::create_dir_all(result.parent().unwrap()).unwrap();
        std::fs::write(&result, doc().to_string()).unwrap();
        make("e1", "evaluate").await;
        assert_eq!(
            report_for(&core, "e1").await.unwrap_err().code,
            ErrorCode::InvalidRequest,
            "still running"
        );
        core.runs
            .finish(
                "e1",
                "completed",
                Some(&result.display().to_string()),
                None,
                &json!({}),
            )
            .await
            .unwrap();
        assert_eq!(report_for(&core, "e1").await.unwrap().evaluated, 36);
        // A training has no such result; a result path outside the project is not read.
        make("t1", "train").await;
        core.runs
            .finish(
                "t1",
                "completed",
                Some(&result.display().to_string()),
                None,
                &json!({}),
            )
            .await
            .unwrap();
        assert!(report_for(&core, "t1").await.is_err());
        let elsewhere = tempfile::tempdir().unwrap();
        let outside = elsewhere.path().join("result.json");
        std::fs::write(&outside, doc().to_string()).unwrap();
        make("e2", "evaluate").await;
        core.runs
            .finish(
                "e2",
                "completed",
                Some(&outside.display().to_string()),
                None,
                &json!({}),
            )
            .await
            .unwrap();
        assert!(report_for(&core, "e2")
            .await
            .unwrap_err()
            .message
            .contains("not inside the project"));
        make("e3", "evaluate").await;
        core.runs
            .finish(
                "e3",
                "completed",
                Some(&root.join("runs/none.json").display().to_string()),
                None,
                &json!({}),
            )
            .await
            .unwrap();
        assert_eq!(
            report_for(&core, "e3").await.unwrap_err().code,
            ErrorCode::NotFound
        );
        assert!(report_for(&core, "nope").await.is_err());
    }

    /// With the real runtime: ML_STUDIO_TEST_PYTHON, ML_STUDIO_TEST_RUNTIME, a 3-class ONNX model that looks at
    /// the colour of an 8x8 image (ML_STUDIO_TEST_MODEL) and a folder of its class folders (ML_STUDIO_TEST_EVAL_DATA).
    #[tokio::test]
    #[ignore = "needs the real runtime, a model and a dataset: see the doc comment"]
    async fn a_real_evaluation_in_the_sandbox_is_read_back_as_a_report() {
        use tokio_util::sync::CancellationToken;
        let python = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
        let runtime = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let model = std::env::var("ML_STUDIO_TEST_MODEL").unwrap();
        let data = std::env::var("ML_STUDIO_TEST_EVAL_DATA").unwrap();
        let home = std::path::PathBuf::from(std::env::var("HOME").unwrap());
        let dir = tempfile::Builder::new()
            .prefix(".mlstudio-real-eval-")
            .tempdir_in(home)
            .unwrap();
        std::fs::copy(&model, dir.path().join("m.onnx")).unwrap();
        // The dataset is outside the project, mounted by path and named in the run.
        let datasets_home = tempfile::Builder::new()
            .prefix(".mlstudio-real-eval-data-")
            .tempdir_in(std::path::PathBuf::from(std::env::var("HOME").unwrap()))
            .unwrap();
        let external = datasets_home.path().join("colours");
        assert!(std::process::Command::new("cp")
            .args(["-R", &data, &external.display().to_string()])
            .status()
            .unwrap()
            .success());
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = std::path::PathBuf::from(&project.root_path);
        // Evaluation runs on the project's own environment: point it at the one that has the libraries.
        std::os::unix::fs::symlink(
            python.parent().unwrap().parent().unwrap(),
            root.join(".venv"),
        )
        .unwrap();
        crate::mounts::mount_with(
            &core,
            &project.id,
            &external.display().to_string(),
            Some("colours"),
        )
        .await
        .unwrap();
        assert!(!root.join("data").exists() && !root.join("colours").exists());
        let pool = workers::WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec =
            workers::WorkerSpec::new(workers::Role::Tasks, &project.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(
                &core,
                &project.id,
                &root,
                workers::Role::Tasks,
                Some(&root.join(".venv/bin/python")),
            )
            .await
            .unwrap(),
        );
        let named =
            json!({"model": root.join("m.onnx").display().to_string(), "dataset": "colours"});
        let chosen = crate::mounts::resolve_names(&core, &project.id, &root, "evaluate", &named)
            .await
            .unwrap();
        let run_dir = root.join("runs/e");
        std::fs::create_dir_all(&run_dir).unwrap();
        let config = crate::jobs::task_config("evaluate", "e", &root, &run_dir, &chosen).unwrap();
        core.runs
            .create(studio_core::NewRun {
                id: "e",
                project_id: &project.id,
                kind: "evaluate",
                name: "e",
                config: &chosen,
                resumed_from: None,
            })
            .await
            .unwrap();
        crate::jobs::drive(
            core.clone(),
            pool.clone(),
            spec,
            "e".into(),
            "evaluate.model",
            config,
            CancellationToken::new(),
            || {},
        )
        .await;
        let run = core.runs.get("e").await.unwrap();
        assert_eq!(run.status, "completed", "{run:?}");
        let report = report_for(&core, "e").await.unwrap();
        assert_eq!(
            (report.task.as_str(), report.evaluated),
            ("classification", 36)
        );
        assert_eq!(report.metrics["accuracy"], 1.0);
        assert_eq!(
            report
                .classes
                .iter()
                .map(|c| c.name.as_str())
                .collect::<Vec<_>>(),
            vec!["0_red", "1_green", "2_blue"]
        );
        let confusion = report.confusion.unwrap();
        assert_eq!(
            confusion.matrix,
            vec![vec![12, 0, 0], vec![0, 12, 0], vec![0, 0, 12]]
        );
        assert_eq!(report.mistake_count, 0);
        assert!(!report.curves.is_empty());
        pool.shutdown().await;
    }
}
