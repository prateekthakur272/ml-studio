# Sandbox

Code that comes from a project, or from a file the user opens, runs confined.
The confinement belongs to the **project**: its policy is in the project's own
folder, and nothing in the app's settings widens it.

## What runs confined

| What | Where | Policy |
|------|-------|--------|
| A notebook's kernel | `services/notebook.py` | The project's (below) |
| A pickled model file loaded for inspection | `services/pickle_loader.py` | Fixed: no network, writes only its own temporary folder, reads only a copy of the file |
| Conversion to ONNX, training, llama.cpp | `services/conversion.py`, `training.py`, `adapters/llm` | Fixed, as above (training also reads its dataset) |

## The project's policy

`<project>/.mlstudio/sandbox.json`, written from *Project settings → Sandbox*
(and the network switch in a notebook's Python dialog):

```json
{ "version": 1, "network": false, "readable": ["/data/shared"] }
```

A kernel of the project may:

- **change** the project's folder, and nothing else (its own temporary folder
  aside, which is made for it and removed with it);
- **read** the project, its Python (the environment and the installation under
  it), the project's datasets and models wherever they are kept (added
  automatically), and the folders in `readable`. The rest of the user's home
  folder is closed to it;
- **use the network** only if `network` is true. It can always talk to the app
  over Unix sockets in its private folder.

A missing or broken file is the closed policy. Only a plain `true` opens the
network. Changing the policy stops the kernels that run, so the next run starts
under the new one. Policies are per project: two projects never share one.

The kernel also gets a small environment, not ours: no tokens or keys of the
user's reach it. Its home, caches, IPython and Matplotlib folders are in its own
temporary folder, so nothing is written elsewhere. Installing packages from a
notebook (`!pip install`) therefore fails (the environment is read-only and
there is no network); packages are added from the Python dialog, which uses
`uv` outside the sandbox.

## How

- **macOS:** `sandbox-exec` with a profile built per run (`services/sandbox.py`).
  Checked: a confined Python cannot read or write the user's home folder, cannot
  connect or listen on the network, can write in the project, and can use Unix
  sockets. Paths must be real paths (`/var` is a link to `/private/var`).
- **Linux:** bubblewrap: a read-only view of the system, an empty home, the
  project and allowed folders bound in, a network namespace unless allowed.
  **Not run here**; interrupting a cell relies on bwrap passing the signal on.
- **Windows:** there is no sandbox. The kernel runs unconfined and says so: the
  toolbar shows "not sandboxed" and the Python dialog explains. The trust
  question is then the only control.

`KernelInfo.sandbox` reports `confined`, `confined, network allowed` or
`none: <why>`.

## Loading files that ask to run code

A PyTorch checkpoint that kept its `argparse.Namespace`, or a scikit-learn
pickle, cannot be read without running the code in it. The app does not do that
by itself. If the user chooses **Load in the sandbox** and confirms, the file is
copied into a temporary folder and loaded there by `scripts/load_pickle.py` on the project's Python
inside the sandbox above. What comes out is data only: a SafeTensors file with
every array in the object, and the settings it carried (training arguments,
estimator parameters) as text in the file's metadata. The original is never
changed, and the result can be inspected (tensors, values, statistics) but not
run. A file that needs a library the sandbox's Python lacks says which.

## What a sandbox does not do

It limits damage; it is not a promise. A kernel can still read and change the
whole project folder and, with network on, send what it can read anywhere. It
shares the user's machine and processor, and a flaw in the operating system's
sandbox is a flaw here. Trust (a question per notebook) stays.
