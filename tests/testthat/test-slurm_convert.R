test_that("slurm_convert errors when the input directory is missing", {
  output <- withr::local_tempdir()

  expect_error(
    slurmwiz::slurm_convert(
      input = file.path(tempdir(), "missing-input"),
      output = output,
      format_out = "mzML",
      conversion_args = "peakPicking true 1-"
    ),
    "input directory does not exist"
  )
})

test_that("slurm_convert errors when the forbidden filter is supplied", {
  input <- withr::local_tempdir()
  output <- withr::local_tempdir()
  file.create(file.path(input, "sample.raw"))

  expect_error(
    slurmwiz::slurm_convert(
      input = input,
      output = output,
      format_out = "mzML",
      conversion_args = "peakPicking true -1"
    ),
    "Incorrect filter argument detected"
  )
})

test_that("slurm_convert creates output, writes script and submits the job", {
  input <- withr::local_tempdir()
  parent <- withr::local_tempdir()
  output <- file.path(parent, "converted")
  file.create(file.path(input, c("a.raw", "b.raw")))

  fake_script <- file.path(tempdir(), "fake-job.slurm")
  captured <- list(
    create = NULL,
    submit = NULL
  )

  local_mocked_bindings(
    read_system_params = function() {
      list(
        JOB_NAME = "test-job",
        IMAGE = "/images/pwiz.sif",
        TMPMYWINEPREFIX = "/tmp/wineprefix",
        TMPDIR = tempdir()
      )
    },
    create_slurm_script = function(slurm_preamble, singularity_command, tmp_dir) {
      captured$create <<- list(
        slurm_preamble = slurm_preamble,
        singularity_command = singularity_command,
        tmp_dir = tmp_dir
      )
      fake_script
    },
    submit_slurm_job = function(script_path) {
      captured$submit <<- script_path
      0
    },
    .package = "slurmwiz"
  )

  expect_message(
    result <- slurmwiz::slurm_convert(
      input = input,
      output = output,
      format_out = "mzML",
      conversion_args = c("peakPicking true 1-", "msLevel 1")
    ),
    "creating now"
  )

  expect_null(result)
  expect_true(dir.exists(output))
  expect_match(captured$create$slurm_preamble, "#SBATCH --job-name=test-job", fixed = TRUE)
  expect_false(grepl("#SBATCH --array", captured$create$slurm_preamble, fixed = TRUE))
  expect_match(captured$create$singularity_command, "'/images/pwiz.sif' mywine msconvert", fixed = TRUE)
  expect_match(captured$create$singularity_command, "--filter 'peakPicking true 1-'", fixed = TRUE)
  expect_match(captured$create$singularity_command, "--filter 'msLevel 1'", fixed = TRUE)
  expect_match(captured$create$singularity_command, "/data/*.raw -o /outpath", fixed = TRUE)
  expect_equal(captured$create$tmp_dir, tempdir())
  expect_equal(captured$submit, fake_script)
})

test_that("array tasks convert the inputs assigned at submission", {
  skip_if(Sys.which("bash") == "")
  parent <- withr::local_tempdir()
  input <- file.path(parent, "raw data")
  output <- file.path(parent, "converted data")
  scratch <- file.path(parent, "node scratch")
  dir.create(input)
  dir.create(output)
  dir.create(scratch)
  file.create(file.path(input, c("a sample.raw", "b'${sample}.raw", "skip.mzML", "notes")))
  dir.create(file.path(input, "c sample.raw"))
  selected <- list.files(input, pattern = "\\.raw$")

  module <- file.path(parent, "module")
  singularity <- file.path(parent, "singularity")
  capture <- file.path(parent, "arguments.txt")
  writeLines(c("#!/bin/bash", '[[ "$*" == "load apptainer" ]]'), module)
  writeLines(c("#!/bin/bash", 'printf "%s\\n" "$@" > "$CAPTURE"',
               'exit "${CONVERSION_STATUS:-0}"'), singularity)
  Sys.chmod(c(module, singularity), "0755")
  withr::local_envvar(c(
    PATH = paste(parent, Sys.getenv("PATH"), sep = .Platform$path.sep),
    CAPTURE = capture,
    SLURM_TMPDIR = scratch,
    CONVERSION_STATUS = NA
  ))

  submissions <- character()
  local_mocked_bindings(
    read_system_params = function() {
      list(JOB_NAME = "test-job", IMAGE = "/images/pwiz sandbox", TMPDIR = parent)
    },
    submit_slurm_job = function(script_path) {
      submissions <<- c(submissions, script_path)
      0L
    },
    .package = "slurmwiz"
  )

  filters <- c("peakPicking true 1-", "titleMaker <RunId> $literal")
  expect_null(slurmwiz::slurm_convert(input, output, "mzML", filters,
    array = TRUE, files_per_task = 2, max_concurrent = 1
  ))
  expect_length(submissions, 1L)
  script <- readLines(submissions)
  expect_true(all(c("#SBATCH --array=0-1%1", "#SBATCH --output=myScript.o%A_%a",
                    "#SBATCH --error=myScript.e%A_%a") %in% script))

  # New inputs must not change the mapping between array indices and filenames.
  file.create(file.path(input, "0 later.raw"))
  run_task <- function(id, status = "0") {
    withr::local_envvar(c(SLURM_ARRAY_TASK_ID = id, CONVERSION_STATUS = status))
    system2("bash", shQuote(submissions), stdout = FALSE, stderr = FALSE)
  }
  for (id in c("1", "0")) {
    expect_equal(run_task(id), 0L)
    expected_files <- if (id == "0") selected[1:2] else selected[3]
    args <- readLines(capture)
    expect_equal(args[startsWith(args, "/data/")], paste0("/data/", expected_files))
    expect_equal(args[which(args == "--filter") + 1L], filters)
    expect_true(all(c(paste0(input, ":/data"), paste0(output, ":/outpath"),
                      "/images/pwiz sandbox", "--mzML") %in% args))
    expect_length(list.files(scratch), 0L)
  }
  expect_equal(run_task("0", status = "7"), 7L)
  expect_length(list.files(scratch), 0L)
  expect_equal(run_task("2"), 1L)
  expect_equal(run_task(NA_character_), 1L)
})

test_that("array mode defaults to one input per task and reports submission failure", {
  input <- withr::local_tempdir()
  output <- withr::local_tempdir()
  scripts <- withr::local_tempdir()
  file.create(file.path(input, c("a.raw", "b.raw")))

  local_mocked_bindings(
    read_system_params = function() {
      list(JOB_NAME = "test-job", IMAGE = "/images/pwiz.sif", TMPDIR = scripts)
    },
    submit_slurm_job = function(script_path) {
      expect_true("#SBATCH --array=0-1" %in% readLines(script_path))
      1L
    },
    .package = "slurmwiz"
  )

  expect_error(slurmwiz::slurm_convert(input, output, "mzML", NULL, array = TRUE),
               "sbatch failed to submit the job array")
})

test_that("array mode rejects invalid settings and directories without inputs", {
  input <- withr::local_tempdir()
  output <- withr::local_tempdir()
  file.create(file.path(input, "extensionless"))

  convert <- function(...) slurmwiz::slurm_convert(input, output, "mzML", NULL, ...)
  for (value in list(1, c(TRUE, FALSE), NA)) {
    expect_error(convert(array = value), "array must be TRUE or FALSE")
  }
  for (value in list("2", c(1, 2), Inf, 0, 1.5, .Machine$integer.max + 1)) {
    expect_error(convert(array = TRUE, files_per_task = value),
                 "files_per_task must be a positive whole number")
  }
  expect_error(convert(array = TRUE, max_concurrent = 0),
               "max_concurrent must be a positive whole number")
  expect_error(convert(files_per_task = 2), "require array = TRUE")
  expect_error(convert(max_concurrent = 2), "require array = TRUE")
  expect_error(convert(array = TRUE), "No conversion inputs")
})
