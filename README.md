# slurmwiz

[![Lifecycle: stable](https://img.shields.io/badge/lifecycle-stable-brightgreen.svg)](https://lifecycle.r-lib.org/articles/stages.html#stable) [![R-CMD-check](https://github.com/wilsontom/slurmwiz/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/wilsontom/slurmwiz/actions/workflows/R-CMD-check.yaml) [![test-coverage](https://github.com/wilsontom/slurmwiz/actions/workflows/test-coverage.yaml/badge.svg)](https://github.com/wilsontom/slurmwiz/actions/workflows/test-coverage.yaml) [![test-coverage](https://raw.githubusercontent.com/wilsontom/slurmwiz/coverage/badges/coverage.svg)](https://github.com/wilsontom/slurmwiz/actions/workflows/test-coverage.yaml) ![License](https://img.shields.io/badge/license-GNU%20GPL%20v3.0-blue.svg "GNU GPL v3.0")


### Getting Started

Before installing the `slurmwiz` R package, the pwiz singularity sandbox needs creating. To do this, you need to be using a linux filesystem which has `docker` and `singularity` installed. 

```sh
singularity build --sandbox pwiz_sandbox docker://chambm/pwiz-skyline-i-agree-to-the-vendor-licenses
```

Run the following command to make sure that the sandbox is working coorrectly

```sh
singularity exec -w pwiz_sandbox wine msconvert 
```

The sandbox than then be archived, transfered onto your HPC.

```sh
tar --create --file pwiz_sandbox.tar pwiz_sandbox 
scp pwiz_sandbox.tar user@hpc
```

### Installing slurmwiz

Before installing `slurmwiz` the system_config_file needs creating. There are three variables that need setting; `JOB_NAME`, `IMAGE` and `TMPDIR`, the `TMPMYWINEPREFIX` should be fine using the pre-filled value. 

`JOB_NAME:` - This should be a character string of the job name that SLURM will use.

`IMAGE:` - This is a character string of the location of the pwiz sandbox image, you created in the previous step.

`TMPDIR:` - This is a character string of a directory path that can be used for temporary file creation. It is recommened that this is set to a location in your HPC's scratch space. 


One the `system_config_file.yml` is completem, then the package can be built and installed using the following:

`R CMD build slurmwiz`

`R CMD INSTALL slurmwiz_0.2.0.tar.gz`




### Converting Files

Load the `slurmwiz` library and run the `slurm_convert` function to submit your msconvert job to the SLURM workload manager.

```r
library(slurmwiz)

slurm_convert(input = '/scratch/my_raw_files', output = '/scratch/my_mzml_data', format_out = 'mzML', conversion_args = NULL)

```

For larger batches, set `array = TRUE` to submit the whole directory with one
`sbatch` call. Each task converts one input by default. All tasks use the same
output format and filters.

```r
slurm_convert(
  input = '/scratch/my_raw_files',
  output = '/scratch/my_mzml_data',
  format_out = 'mzML',
  conversion_args = 'peakPicking true 1-',
  array = TRUE,
  files_per_task = 5,
  max_concurrent = 20
)
```

With these settings, 3,000 inputs form 600 tasks, with up to 20 running at once.
Increase `files_per_task` if needed to fit your cluster's job array limit.
The submitted script records the top-level inputs with the most common nonempty
extension, including directory-based datasets such as `.d` or `.raw`.
The input directory, output directory and container image must be accessible
from the compute nodes. Each task creates and removes its own Wine prefix in
`SLURM_TMPDIR`, `TMPDIR` or `/dev/shm`, in that order.
Array logs use `myScript.o<job_id>_<task_id>` and `myScript.e<job_id>_<task_id>`.


