# workflows

A workflow is a saved list of steps (train, evaluate) with the steps each one needs. This project holds what
does not depend on the app: the definition, checking it (names, unknown or circular `needs`, references to
outputs), putting the steps in order, running them one after another through a `StepRunner` the caller gives,
and saving definitions as JSON files in a folder.

A step's setting can be `{"from": "<step id>"}`: it is replaced by the output of that step (a trained model's path)
when the step starts. The step must be in the step's `needs`. When one step fails or is cancelled, the steps after
it are skipped. Steps run one at a time, in dependency order (ties keep the order they were written in).

It does not start processes and does not know where the app keeps run records: the app's runner starts the real runs.
