"""Every dataset format, on tiny datasets written here."""

import json

import pytest
from PIL import Image

from adapters import datasets
from adapters.base.errors import AdapterError


def image(path, size=(100, 50)):
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.new("RGB", size, (10, 20, 30)).save(path)


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def first_box(root):
    return datasets.read_sample(str(root), "", 0, 64)[1]["boxes"][0]


def test_coco(tmp_path):
    image(tmp_path / "images" / "a.jpg")
    document = {
        "images": [
            {"id": 1, "file_name": "a.jpg", "width": 100, "height": 50},
            {"id": 2, "file_name": "../outside.jpg", "width": 10, "height": 10},
        ],  # fmt: skip
        "categories": [{"id": 7, "name": "cat"}],
        "annotations": [
            {"id": 1, "image_id": 1, "category_id": 7, "bbox": [10, 5, 20, 10]},
            {"id": 2, "image_id": 1, "category_id": 9, "bbox": [0, 0, 1, 1]},
        ],  # fmt: skip
    }
    write(tmp_path / "annotations" / "instances_val.json", json.dumps(document))
    found = datasets.describe(str(tmp_path))
    assert (found["format"], found["task"]) == ("coco", "detection")
    assert (found["sample_count"], found["box_count"], found["splits"]) == (2, 1, {"val": 2})
    assert {p["kind"] for p in found["problems"]} == {"missing image", "bad annotation"}
    assert first_box(tmp_path)["box"] == [0.1, 0.1, 0.3, 0.3]


def test_coco_one_file_in_each_split_folder(tmp_path):
    """Roboflow's layout: a COCO file and its pictures in each of `train/`, `valid/`, `test/`."""
    for split, name, category in [
        ("train", "a.jpg", 5),
        ("valid", "b.jpg", 9),
        ("test", "c.jpg", 5),
    ]:
        image(tmp_path / split / name)
        document = {
            "images": [{"id": 1, "file_name": name, "width": 100, "height": 50}],
            "categories": [{"id": 5, "name": "rack"}, {"id": 9, "name": "switch"}],
            "annotations": [
                {"id": 1, "image_id": 1, "category_id": category, "bbox": [10, 5, 20, 10]}
            ],
        }  # fmt: skip
        write(tmp_path / split / "_annotations.coco.json", json.dumps(document))
    found = datasets.describe(str(tmp_path))
    assert (found["format"], found["task"]) == ("coco", "detection")
    assert found["splits"] == {"train": 1, "val": 1, "test": 1}
    assert [c["name"] for c in found["classes"]] == ["rack", "switch"]
    assert (found["sample_count"], found["box_count"], found["problem_count"]) == (3, 3, 0)
    # The pictures were found beside their file.
    assert first_box(tmp_path)["label"] == "rack"


def test_a_csv_at_the_top_does_not_hide_split_coco_files(tmp_path):
    image(tmp_path / "train" / "a.jpg")
    document = {
        "images": [{"id": 1, "file_name": "a.jpg", "width": 100, "height": 50}],
        "categories": [{"id": 1, "name": "rack"}],
        "annotations": [{"id": 1, "image_id": 1, "category_id": 1, "bbox": [1, 1, 5, 5]}],
    }  # fmt: skip
    write(tmp_path / "train" / "_annotations.coco.json", json.dumps(document))
    write(tmp_path / "sources.csv", "image,from\na.jpg,web\n")
    assert datasets.describe(str(tmp_path))["format"] == "coco"


def test_yolo(tmp_path):
    image(tmp_path / "images" / "train" / "a.png")
    image(tmp_path / "images" / "val" / "b.png")
    write(tmp_path / "data.yaml", "names: [cat, dog]\n")
    write(
        tmp_path / "labels" / "train" / "a.txt", "1 0.5 0.5 0.2 0.4\nnonsense\n0 0.9 0.5 0.4 0.1\n"
    )
    found = datasets.describe(str(tmp_path))
    assert found["format"] == "yolo" and found["splits"] == {"train": 1, "val": 1}
    assert [c["count"] for c in found["classes"]] == [1, 1]
    assert found["unlabelled_count"] == 1
    assert {p["kind"] for p in found["problems"]} == {"bad annotation", "box outside the image"}
    assert first_box(tmp_path) == {
        "index": 1,
        "label": "dog",
        "score": 1.0,
        "box": [0.4, 0.3, 0.6, 0.7],
    }
    page = datasets.list_samples(str(tmp_path), class_index=1)
    assert page["total"] == 1 and page["samples"][0]["name"].endswith("a.png")


def test_voc(tmp_path):
    image(tmp_path / "JPEGImages" / "a.jpg")
    xml = ("<annotation><size><width>100</width><height>50</height></size><object>"
           "<name>cat</name><bndbox><xmin>10</xmin><ymin>5</ymin><xmax>30</xmax>"
           "<ymax>15</ymax></bndbox></object></annotation>")  # fmt: skip
    write(tmp_path / "Annotations" / "a.xml", xml)
    write(tmp_path / "Annotations" / "b.xml", '<!DOCTYPE x [<!ENTITY a "b">]><annotation/>')
    write(tmp_path / "ImageSets" / "Main" / "train.txt", "a\n")
    found = datasets.describe(str(tmp_path))
    assert found["format"] == "voc" and found["splits"]["train"] == 1
    assert first_box(tmp_path)["box"] == [0.1, 0.1, 0.3, 0.3]
    assert "bad annotation" in {p["kind"] for p in found["problems"]}


def test_image_folders_and_a_project_split(tmp_path):
    for label in ("cat", "dog"):
        for number in range(20):
            image(tmp_path / label / f"{number}.jpg", (8, 8))
    found = datasets.describe(str(tmp_path))
    assert (found["format"], found["task"], found["sample_count"]) == (
        "folders",
        "classification",
        40,
    )
    assert [c["count"] for c in found["classes"]] == [20, 20]
    options = json.dumps({"split": {"train": 0.5, "val": 0.25, "test": 0.25, "seed": 3}})
    first = datasets.describe(str(tmp_path), options)["splits"]
    assert sum(first.values()) == 40 and len(first) == 3
    assert datasets.describe(str(tmp_path), options)["splits"] == first


def test_csv_classes_and_quantities(tmp_path):
    write(tmp_path / "a.csv", "x,label\n1,yes\n2,no\n3,\n")
    found = datasets.describe(str(tmp_path / "a.csv"))
    assert found["task"] == "classification" and [c["name"] for c in found["classes"]] == [
        "no",
        "yes",
    ]
    assert found["problems"][0]["kind"] == "missing value"
    write(tmp_path / "b.csv", "x,price\n" + "".join(f"{i},{i * 1.5}\n" for i in range(30)))
    found = datasets.describe(str(tmp_path / "b.csv"), json.dumps({"target": "price"}))
    assert found["task"] == "regression" and sum(found["target"]["counts"]) == 30


def test_refusals(tmp_path):
    write(tmp_path / "notes.txt", "hello")
    with pytest.raises(AdapterError, match="not a recognised dataset"):
        datasets.describe(str(tmp_path))
    with pytest.raises(AdapterError, match="add up to 1"):
        datasets.describe(str(tmp_path), json.dumps({"split": {"train": 2}}))
    with pytest.raises(AdapterError, match="not found"):
        datasets.describe(str(tmp_path / "missing"))
