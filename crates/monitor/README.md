# monitor

What the machine and the app's processes are using: CPU, memory, the disk the project is on, and the
CPU and memory of chosen process trees (a training run is a process with children). It reads the operating
system (sysinfo) and never touches the app's own state.

GPU: only NVIDIA through `nvidia-smi`, when it is installed. The output parser is tested on sample text;
it has not been run against real NVIDIA hardware. Apple GPUs and others are reported as "not measured",
not guessed.
