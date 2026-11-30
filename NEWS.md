# slurmwiz v0.2.0

* `slurm_convert(array = TRUE)` submits one Slurm job array with a shared output format and filters. Use `files_per_task` to group inputs and `max_concurrent` to limit simultaneous tasks. Each task gets its own logs.

# slurmwiz v0.1.4

* Add GitHub Actions coverage workflow and README badge
* Exclude generated coverage badge assets from package builds
* Avoid redundant package reloads in test helpers

# slurmwiz v0.1.3

* Refactor code to improve maintenance
* Add test coverage

# slurmwiz v0.1.2

* Auto-detect file input type
* Add format out type as function argument

# slurmwiz v0.1.1

* Update argument names and add more documentation

# slurmwiz v0.1.0

* Basic functionality for converting raw mass spectrometry files using the msconvert singularity container through a SLURM workload manager

