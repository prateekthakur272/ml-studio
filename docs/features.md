# Features

## Projects

A project is a folder. The side pane is arranged by what things are: **Overview**, **Environment**, then **Data**,
**Models**, **Experiments**, **Automations** and **Notebooks**, with a strip for what is running now. The rail beside
it switches between Project, Issues and Runs. The app remembers how you left each project.

## Models

| Format | Inspect | Tensor values | Run |
|---|---|---|---|
| ONNX `.onnx` | graph | initializers | yes |
| TensorFlow Lite `.tflite` | graph | constants | yes |
| PyTorch `.pt` `.pth` `.bin` | weights only | yes | no |
| SafeTensors `.safetensors` | weights only | yes | no |
| GGUF `.gguf` | weights only | yes | chat |
| Keras / HDF5 | yes | yes | no |
| NumPy `.npy` `.npz` | weights only | yes | no |

- Graph view with search, filters and node details; tensor browser with statistics and values.
- **Make a runnable model:** weights are loaded into a structure the app can build (simple CNN, ResNet, MobileNet,
  EfficientNet) and written as ONNX. Only the numbers are read.
- **Convert a full pickled model:** this runs the file's code, so it asks first and runs in a sandbox. It is not
  available where there is no sandbox.

## Playground

- Input from a picture, the camera, text or raw tensors.
- Classification and detection results, with history.
- Chat for GGUF models.
- **Benchmark:** warm-up and timed runs, percentiles and throughput, across execution providers, copied as CSV.
- **Compare:** one input on two models or two providers, with every output diffed.

## Datasets

COCO, YOLO, Pascal VOC, class folders and CSV, read in place and never changed. Samples can be filtered by split,
class and problem. Statistics, a list of problems, and train/validation/test splits kept by the app.

## Training and evaluation

- **Training:** image classification (simple CNN, ResNet, MobileNetV3, EfficientNet-B0), optionally starting from
  weights, exported to ONNX. A run can be cancelled and resumed.
- **Evaluation:** classification and detection scores, confusion matrix, curves and wrong samples.
- Both run on the project's Python. Run records and metrics are kept in the project.

## Workflows and presets

A workflow chains training and evaluation steps, and a later step can use an earlier step's model. A preset saves a
run's settings for reuse.

## Notebooks

Jupyter notebooks on the project's Python, one kernel per notebook. A notebook runs only after you trust it, and its
kernel is confined to the project. Datasets and folders are reached by name through `MLSTUDIO_DATASETS` and
`MLSTUDIO_DIRECTORIES`.

## Environment

Create the project's environment, add and remove packages, reinstall from the lock file and set package indexes.
Packages a run needs are installed before it starts.

## Desktop

A command palette that runs any command and opens the project's models, datasets, runs, workflows and notebooks;
a native menu bar on macOS and an in-window one on Windows and Linux; light and dark themes; a
picture viewer (zoom, channels, comparison), an inspector, and a tasks and logs panel.
