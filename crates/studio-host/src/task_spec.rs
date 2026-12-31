//! A run's settings, as the task contract's typed messages (`contracts/proto/mlstudio/runtime/v1/tasks.proto`).
//!
//! The settings arrive as JSON from a screen (and are completed by `jobs::task_config`); this is where they become the
//! messages the runtime takes, with the types checked. A key the contract does not have is left out, and a value of the
//! wrong type is an error that names the key, instead of something the runtime finds out later.

use serde_json::Value;
use studio_core::AppError;
use workers::proto::runtime::v1::task_spec::Task;
use workers::proto::runtime::v1::{
    Augmentation, ConvertModel, ConvertWeights, EvaluateModel, LoadModel, SelfTest, TaskSpec,
    TrainClassifier,
};

type Result<T> = std::result::Result<T, AppError>;

fn wrong(key: &str, wanted: &str) -> AppError {
    AppError::invalid(format!("'{key}' must be {wanted}."))
}

/// Text (empty when left out). A JSON object is passed as its text, for the options the dataset service reads as one.
fn text(config: &Value, key: &str) -> Result<String> {
    match config.get(key) {
        None | Some(Value::Null) => Ok(String::new()),
        Some(Value::String(s)) => Ok(s.clone()),
        Some(Value::Object(_)) if matches!(key, "dataset_options" | "options") => {
            Ok(config[key].to_string())
        }
        Some(_) => Err(wrong(key, "text")),
    }
}

fn opt_text(config: &Value, key: &str) -> Result<Option<String>> {
    Ok(Some(text(config, key)?).filter(|s| !s.is_empty()))
}

fn opt_whole(config: &Value, key: &str) -> Result<Option<i32>> {
    match config.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().filter(|f| f.fract() == 0.0).map(|f| f as i64))
            .and_then(|v| i32::try_from(v).ok())
            .map(Some)
            .ok_or_else(|| wrong(key, "a whole number")),
        Some(_) => Err(wrong(key, "a whole number")),
    }
}

fn opt_number(config: &Value, key: &str) -> Result<Option<f64>> {
    match config.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Number(n)) => Ok(n.as_f64()),
        Some(_) => Err(wrong(key, "a number")),
    }
}

fn opt_flag(config: &Value, key: &str) -> Result<Option<bool>> {
    match config.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Bool(b)) => Ok(Some(*b)),
        Some(_) => Err(wrong(key, "true or false")),
    }
}

fn flag(config: &Value, key: &str) -> Result<bool> {
    Ok(opt_flag(config, key)?.unwrap_or(false))
}

fn list<T>(config: &Value, key: &str, item: impl Fn(&Value) -> Option<T>) -> Result<Vec<T>> {
    match config.get(key) {
        None | Some(Value::Null) => Ok(vec![]),
        Some(Value::Array(items)) => items
            .iter()
            .map(|v| item(v).ok_or_else(|| wrong(key, "a list of the right kind of values")))
            .collect(),
        Some(_) => Err(wrong(key, "a list")),
    }
}

fn augmentation(config: &Value) -> Result<Option<Augmentation>> {
    match config.get("augment") {
        None | Some(Value::Null) => Ok(None),
        Some(object @ Value::Object(_)) => Ok(Some(Augmentation {
            // The settings screen sends these as true/false or, for `shift`, a number of pixels.
            flip: opt_flag(object, "flip")?,
            color: opt_flag(object, "color")?,
            shift: opt_whole(object, "shift")?,
        })),
        Some(_) => Err(wrong("augment", "an object")),
    }
}

/// The message for `task_type` (the host's name for a kind of run) with `config`.
pub(crate) fn spec_of(task_type: &str, config: &Value) -> Result<TaskSpec> {
    let task = match task_type {
        "diagnostics.self_test" => Task::SelfTest(SelfTest {
            steps: opt_whole(config, "steps")?,
            step_seconds: opt_number(config, "step_seconds")?,
        }),
        "train.classifier" => Task::Train(TrainClassifier {
            project: text(config, "project")?,
            dataset: text(config, "dataset")?,
            dataset_options: text(config, "dataset_options")?,
            run_dir: text(config, "run_dir")?,
            output_dir: text(config, "output_dir")?,
            python: text(config, "python")?,
            weights: text(config, "weights")?,
            name: text(config, "name")?,
            model: opt_text(config, "model")?,
            optimizer: opt_text(config, "optimizer")?,
            device: opt_text(config, "device")?,
            epochs: opt_whole(config, "epochs")?,
            batch_size: opt_whole(config, "batch_size")?,
            image_size: opt_whole(config, "image_size")?,
            lr: opt_number(config, "lr")?,
            weight_decay: opt_number(config, "weight_decay")?,
            seed: opt_whole(config, "seed")?,
            resume: opt_flag(config, "resume")?,
            augment: augmentation(config)?,
        }),
        "evaluate.model" => Task::Evaluate(EvaluateModel {
            project: text(config, "project")?,
            python: text(config, "python")?,
            model: text(config, "model")?,
            dataset: text(config, "dataset")?,
            dataset_options: text(config, "dataset_options")?,
            output: text(config, "output")?,
            split: text(config, "split")?,
            // A model class the dataset does not have is `null` in the settings and -1 in the message.
            mapping: list(config, "mapping", |v| match v {
                Value::Null => Some(-1),
                other => other.as_i64().and_then(|n| i32::try_from(n).ok()),
            })?,
            confidence: opt_number(config, "confidence")?,
            overlap: opt_number(config, "overlap")?,
            options: text(config, "options")?,
        }),
        "convert.pytorch_to_onnx" => Task::ConvertModel(ConvertModel {
            project: text(config, "project")?,
            python: text(config, "python")?,
            source: text(config, "source")?,
            output_dir: text(config, "output_dir")?,
            allow_code_execution: flag(config, "allow_code_execution")?,
            input_shape: list(config, "input_shape", |v| {
                v.as_i64().and_then(|n| i32::try_from(n).ok())
            })?,
        }),
        "convert.weights_to_onnx" => Task::ConvertWeights(ConvertWeights {
            project: text(config, "project")?,
            python: text(config, "python")?,
            source: text(config, "source")?,
            output_dir: text(config, "output_dir")?,
            architecture: text(config, "architecture")?,
            classes: opt_whole(config, "classes")?,
            class_names: list(config, "class_names", |v| v.as_str().map(String::from))?,
            image_size: opt_whole(config, "image_size")?,
        }),
        "load.pickled_model" => Task::LoadModel(LoadModel {
            project: text(config, "project")?,
            python: text(config, "python")?,
            source: text(config, "source")?,
            output_dir: text(config, "output_dir")?,
            allow_code_execution: flag(config, "allow_code_execution")?,
        }),
        other => {
            return Err(AppError::invalid(format!(
                "'{other}' is not a task the runtime has."
            )))
        }
    };
    Ok(TaskSpec { task: Some(task) })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn train(config: Value) -> Result<TrainClassifier> {
        match spec_of("train.classifier", &config)?.task {
            Some(Task::Train(t)) => Ok(t),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn what_was_left_out_stays_out_so_the_runtimes_defaults_apply() {
        let t = train(json!({"project": "/p", "epochs": 3, "weight_decay": 0})).unwrap();
        assert_eq!((t.epochs, t.lr, t.model), (Some(3), None, None));
        // Zero given on purpose is a value, not "left out".
        assert_eq!(t.weight_decay, Some(0.0));
        assert_eq!(t.project, "/p");
    }

    #[test]
    fn a_screens_numbers_and_options_are_accepted_in_the_forms_it_sends_them() {
        let t = train(json!({
            "epochs": 5.0, "dataset_options": {"split": {"seed": 3}}, "appTask": "ignored",
            "augment": {"flip": true, "shift": 4}
        }))
        .unwrap();
        assert_eq!(t.epochs, Some(5));
        assert_eq!(t.dataset_options, r#"{"split":{"seed":3}}"#);
        let a = t.augment.unwrap();
        assert_eq!((a.flip, a.color, a.shift), (Some(true), None, Some(4)));
    }

    #[test]
    fn a_value_of_the_wrong_type_names_its_key() {
        for (config, key) in [
            (json!({"epochs": "ten"}), "epochs"),
            (json!({"epochs": 2.5}), "epochs"),
            (json!({"lr": "fast"}), "lr"),
            (json!({"resume": 1}), "resume"),
            (json!({"model": 7}), "model"),
            (json!({"augment": 3}), "augment"),
        ] {
            let error = train(config).unwrap_err();
            assert!(
                error.message.contains(&format!("'{key}'")),
                "{}",
                error.message
            );
        }
    }

    #[test]
    fn each_kind_of_run_becomes_its_message() {
        let eval = spec_of(
            "evaluate.model",
            &json!({"model": "/m.onnx", "mapping": [0, null, 2], "confidence": 0.5,
                    "options": {"resize": "letterbox"}}),
        )
        .unwrap();
        match eval.task {
            Some(Task::Evaluate(e)) => {
                assert_eq!(e.mapping, [0, -1, 2]);
                assert_eq!(e.confidence, Some(0.5));
                assert_eq!(e.options, r#"{"resize":"letterbox"}"#);
            }
            other => panic!("{other:?}"),
        }
        let load = spec_of("load.pickled_model", &json!({"source": "/m.pt"})).unwrap();
        match load.task {
            Some(Task::LoadModel(l)) => {
                assert!(!l.allow_code_execution, "no consent is no consent")
            }
            other => panic!("{other:?}"),
        }
        let weights = spec_of(
            "convert.weights_to_onnx",
            &json!({"source": "/w.pt", "architecture": "auto", "class_names": ["a", "b"]}),
        )
        .unwrap();
        match weights.task {
            Some(Task::ConvertWeights(w)) => assert_eq!(w.class_names, ["a", "b"]),
            other => panic!("{other:?}"),
        }
        assert!(spec_of("nope", &json!({})).is_err());
    }
}
