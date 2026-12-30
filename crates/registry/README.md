# registry

The files side of the model registry. Registering a model **copies** it into the registry folder
(`<root>/<name>/v<version>/<file name>`) while computing its SHA-256, so a later retraining that overwrites the
original cannot change a registered version. A version can be checked again later: unchanged, changed (with the
new hash) or missing.

It knows nothing about versions' records, runs or stages: those are the app's. Only single files are registered
(an ONNX or SafeTensors file, a checkpoint); folders are refused.
