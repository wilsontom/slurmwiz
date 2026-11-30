read_system_params <- function() {
  yaml::read_yaml(
    system.file("extdata", "system_config_file.yml", package = "slurmwiz")
  )
}

validate_input_directory <- function(input) {
  if (!dir.exists(input)) {
    stop("input directory does not exist")
  }

  invisible(TRUE)
}

ensure_output_directory <- function(output) {
  if (!dir.exists(output)) {
    message("output directory does not exist......creating now")
    dir.create(output)
  }

  invisible(TRUE)
}

validate_conversion_args <- function(conversion_args) {
  if ("peakPicking true -1" %in% conversion_args) {
    stop("Incorrect filter argument detected")
  }

  invisible(TRUE)
}

format_conversion_args <- function(format_out, conversion_args) {
  output_string <- paste0(" --ignoreUnknownInstrumentError ", shQuote(paste0("--", format_out), type = "sh"), " ")
  conversion_args_format <- vapply(conversion_args, function(filter) {
    paste("--filter", shQuote(filter, type = "sh"))
  }, character(1))

  paste0(output_string, paste(conversion_args_format, collapse = " "))
}

build_slurm_preamble <- function(job_name, array_spec = NULL) {
  log_id <- if (is.null(array_spec)) "%J" else "%A_%a"
  paste(c(
    "#!/bin/bash --login",
    "#SBATCH --account=hpcuser",
    paste0("#SBATCH --job-name=", job_name),
    "#SBATCH --ntasks=1",
    "#SBATCH --partition=cpu",
    "#SBATCH --mem=20G",
    paste0("#SBATCH --output=myScript.o", log_id),
    paste0("#SBATCH --error=myScript.e", log_id),
    if (!is.null(array_spec)) paste0("#SBATCH --array=", array_spec),
    "",
    if (!is.null(array_spec)) "set -e",
    "module load apptainer"
  ), collapse = "\n")
}

build_singularity_command <- function(input,
                                      output,
                                      tmp_my_wine_prefix,
                                      image,
                                      conversion_args,
                                      input_files) {
  paste0(
    "singularity exec --cleanenv -B ",
    shQuote(input, type = "sh"),
    ":/data -B ",
    shQuote(output, type = "sh"),
    ":/outpath -B ",
    tmp_my_wine_prefix,
    ":/mywineprefix --writable-tmpfs ",
    shQuote(image, type = "sh"),
    " mywine msconvert",
    conversion_args,
    " ", input_files, " -o /outpath"
  )
}

validate_array_size <- function(value, name) {
  if (!is.numeric(value) || length(value) != 1L || !is.finite(value) ||
      value < 1 || value > .Machine$integer.max || value != floor(value)) {
    stop(name, " must be a positive whole number")
  }
}

list_array_inputs <- function(input) {
  files <- list.files(input)
  extensions <- tools::file_ext(files)
  if (!any(nzchar(extensions))) {
    stop("No conversion inputs with a file extension found in ", input)
  }
  file_ext <- most_common_extension(extensions[nzchar(extensions)])
  files[extensions == file_ext]
}

build_array_setup <- function(files, files_per_task, task_count) {
  c(
    "inputs=(",
    paste0("  ", shQuote(paste0("/data/", files), type = "sh")),
    ")",
    'task_id=${SLURM_ARRAY_TASK_ID:?SLURM_ARRAY_TASK_ID is required}',
    sprintf("if ! [[ $task_id =~ ^(0|[1-9][0-9]*)$ ]] || (( task_id >= %d )); then", task_count),
    '  echo "Invalid array task ID: $task_id" >&2',
    "  exit 1",
    "fi",
    sprintf("offset=$((task_id * %d))", files_per_task),
    sprintf('task_inputs=("${inputs[@]:offset:%d}")', files_per_task),
    'wine_prefix=$(mktemp -d "${SLURM_TMPDIR:-${TMPDIR:-/dev/shm}}/slurmwiz-wine.XXXXXXXX")',
    'trap \'rm -rf -- "$wine_prefix"\' EXIT'
  )
}

create_slurm_script <- function(slurm_preamble, singularity_command, tmp_dir) {
  tmpfilepath <- tempfile(tmpdir = tmp_dir, fileext = ".slurm")
  writeLines(c(slurm_preamble, "\n", singularity_command), tmpfilepath)
  tmpfilepath
}

run_system_command <- function(command) {
  system(command)
}

submit_slurm_job <- function(script_path) {
  run_system_command(paste("sbatch", shQuote(script_path, type = "sh")))
}

#' Convert Raw Files using msconvert and SLURM
#'
#' Submit mass spectrometry data conversions to SLURM using msconvert in Apptainer.
#'
#' @param input Absolute path to the directory containing the inputs.
#' @param output Absolute path to the directory for converted files.
#' @param format_out An `msconvert` output format such as `"mzML"`.
#' @param conversion_args A character vector of filters without the `--filter`
#'   prefix, or `NULL` for no filters.
#' @param array Set to `TRUE` to submit a SLURM job array.
#' @param files_per_task Positive whole number of inputs per array task. Defaults to one.
#' @param max_concurrent Optional positive whole number of array tasks that can run
#'   at once. By default, SLURM applies the cluster's scheduling limits.
#' @details Array mode assigns the visible top-level inputs with the most common
#'   nonempty extension to tasks at submission time. This includes directory-based
#'   datasets. All tasks share the same output format and filters. Increase
#'   `files_per_task` if the number of tasks would exceed the cluster's array limit.
#'   Each array task creates a private Wine prefix under `SLURM_TMPDIR`, `TMPDIR`,
#'   or `/dev/shm`, in that order, and removes it on exit.
#' @return Invisibly, `NULL`. `sbatch` prints the submitted job ID.
#' @examples
#' \dontrun{
#' slurm_convert('/scratch/raw', '/scratch/mzml', 'mzML', 'peakPicking true 1-',
#'               array = TRUE, files_per_task = 5, max_concurrent = 20)
#' }
#' @export
slurm_convert <- function(input, output, format_out, conversion_args,
                          array = FALSE, files_per_task = 1L,
                          max_concurrent = NULL) {
  if (!is.logical(array) || length(array) != 1L || is.na(array)) {
    stop("array must be TRUE or FALSE")
  }
  validate_array_size(files_per_task, "files_per_task")
  if (!is.null(max_concurrent)) {
    validate_array_size(max_concurrent, "max_concurrent")
  }
  if (!array && (files_per_task != 1L || !is.null(max_concurrent))) {
    stop("files_per_task and max_concurrent require array = TRUE")
  }

  system_params <- read_system_params()
  validate_input_directory(input)
  validate_conversion_args(conversion_args)

  array_spec <- NULL
  setup <- NULL
  wine_prefix <- system_params$TMPMYWINEPREFIX
  if (array) {
    files <- list_array_inputs(input)
    task_count <- ceiling(length(files) / files_per_task)
    array_spec <- sprintf("0-%d", task_count - 1)
    if (!is.null(max_concurrent)) {
      array_spec <- paste0(array_spec, sprintf("%%%d", max_concurrent))
    }
    setup <- build_array_setup(files, files_per_task, task_count)
    wine_prefix <- '"$wine_prefix"'
    input_files <- '"${task_inputs[@]}"'
  } else {
    input_files <- paste0("/data/*.", detect_file_type(input))
  }

  ensure_output_directory(output)
  slurm_preamble <- build_slurm_preamble(system_params$JOB_NAME, array_spec)
  singularity_command <- build_singularity_command(
    input = input,
    output = output,
    tmp_my_wine_prefix = wine_prefix,
    image = system_params$IMAGE,
    conversion_args = format_conversion_args(format_out, conversion_args),
    input_files = input_files
  )
  script_path <- create_slurm_script(
    slurm_preamble = slurm_preamble,
    singularity_command = c(setup, singularity_command),
    tmp_dir = system_params$TMPDIR
  )

  status <- submit_slurm_job(script_path)
  if (array && status != 0L) {
    stop("sbatch failed to submit the job array (exit status ", status, ")")
  }
  invisible(NULL)
}
