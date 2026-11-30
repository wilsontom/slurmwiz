#' Detect File Type
#'
#' Detect the main file type in a directory of raw files
#'
#' @param input the absolute file path of the directory of raw files for conversion
#' @return a character string of the file type for conversion
#'
#' @export

detect_file_type <- function(input)
{
  most_common_extension(tools::file_ext(list.files(input)))
}

most_common_extension <- function(extensions) {
  counts <- table(extensions)
  names(counts[which.max(counts)])
}
