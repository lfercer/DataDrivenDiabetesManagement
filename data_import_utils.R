#-----------------------------------------#
#         External libraries              #
#-----------------------------------------#
library(tidyverse)
library(janitor)
library(lubridate)
library(ggplot2)


#-----------------------------------------#
#         Utility functions               #
#-----------------------------------------#

# for loop for subsections of data 
data_frame_delimiter <- " \\*\\*\\*\\*\\*\\*\\*\\*\\*"

# helper function to load data from .txt file
load_df_from_source <- function(source_file, target_df_name) {
  found_frame <- FALSE
  line_nr <- 0
  frame_start <- 0
  frame_end <- 0
  header <- NULL
  
  lines <- readLines(source_file)
  
  for (line in lines) {
    # increment line number while searching
    line_nr <- line_nr + 1
    
    # skip lines that do not contain the data frame delimiter
    if (!grepl(data_frame_delimiter, line)) next # 'next' is a key word that tells the pc to skip to the next iteration of the for loop
    
    # if a frame was found, this delimiter was its end
    if (found_frame) {
      frame_end <- line_nr - 1
      # 'break' is a key word that tells the pc to stop the for-loop
      break
    }
    
    # get name of data frame
    df_name <- str_trim(unlist(strsplit(line, data_frame_delimiter)[1])[1])
    
    # setup 
    if (df_name == target_df_name) {
      found_frame <- TRUE
      frame_start <- line_nr + 2
      
      # get header
      line_parts <- unlist(strsplit(lines[line_nr + 1], ' '))
      header <- line_parts[line_parts != '']
    }
  }
  
  # edge case: No data frame was found
  if (!found_frame) return(NULL)
  
  # edge case: Last data frame is not followed by delimiter
  if (frame_end == 0) frame_end <- line_nr
  
  ## read data frame from file
  df <- read_delim(source_file, show_col_types = FALSE, skip = frame_start, n_max = frame_end - frame_start - 1, col_names = FALSE, delim = "\t")
  colnames(df) <- header
  return(df)
}

# helper function to get dataframes in source file
list_dfs_in_source <- function(source_file) {
  line_nr <- 0
  result <- c()
  
  lines <- readLines(source_file)
  
  for (line in lines) {
    # increment line number while searching
    line_nr <- line_nr + 1
    
    # skip lines that do not contain the data frame delimiter
    if (!grepl(data_frame_delimiter, line)) next
    
    # get name of data frame
    df_name <- str_trim(unlist(strsplit(line, data_frame_delimiter)[1])[1])
    result <- append(result, df_name)
  }
  
  return(result)
}

# helper function to extract an individual study period from single patient dataframe
extract_studyperiod <- function(df, period, study_id) {
  #' extracts the study period of a patient.
  #' @param df imported study data section for a patient where you want to filter out a certain period
  #' @param period study period to select (=1 or 2)
  #' @param study_id the id of the study patient (e.g. "SMASH10")
  
  # empty_vector <- c(NA)
  
  # lookup table with patient & study information
  source_file_periods_df <- as.data.frame(read.csv("data/study_info/periods_changes_03.09.2023_test_for_r_script.csv", header = TRUE, sep = ";")) 
  # source_file_periods_df <- as.data.frame(read.csv("data/study_info/periods_changes_03.09.2023.csv", header = TRUE, sep = ";"))
  
  patient_info <- source_file_periods_df[source_file_periods_df$study_id == study_id,]
  
  to_POSIXct_EU <- function(data) {force_tz(as.POSIXct(data, format="%d.%m.%Y %H:%M"), tz = "UTC")}
  to_POSIXct_US <- function(data) {force_tz(as.POSIXct(data, format="%d/%m/%Y %H:%M"), tz = "UTC")}
  
  t_start <- to_POSIXct_EU(patient_info$date_time_start)
  t_end_p1 <- to_POSIXct_EU(patient_info$date_time_endp1)
  t_switch <-to_POSIXct_EU(patient_info$date_time_switch)
  t_end_p2 <- to_POSIXct_EU(patient_info$date_time_endp2)
  
  
  # if (is.na(t_switch)) {
  #   return(NA)
  # } else {
  #### maybe remove NA values here? 
  # # Trial to have results from dropouts as NA and not 0.0000000 ; ########################################### not working yet
  # if (nrow(glucose_concentration_by_period <= 1)) {
  #   result <- c(NA, NA, NA, NA, NA, NA)
  # } else {
  
  df$Time <- to_POSIXct_US(df$Time)
  
  
  if (period == 1) {
    return(df[df$Time <= t_end_p1 & df$Time >= t_start, ])
  } else if (period == 2) {
    return(df[df$Time >= t_switch & df$Time <= t_end_p2, ])
  } else {
    print("Only period 1 or 2 exists.")
  }
  # }
}
# tmp <- extract_studyperiod(insulin_infusion, 2, "SMASH22")



extract_month <- function(df, month, study_id) {
  #' extracts the study period of a patient.
  #' @param df imported study data section for a patient where you want to filter out a certain period
  #' @param period study month to select (=1-6)
  #' @param study_id the id of the study patient (e.g. "SMASH10")
  
  # empty_vector <- c(NA)
  
  # lookup table with patient & study information
  source_file_months_df <- as.data.frame(read.csv("data/study_info/months_weeks_relevant.csv", header = TRUE, sep = ";")) 
  # source_file_months_df <- as.data.frame(read.csv("data/study_info/periods_changes_03.09.2023.csv", header = TRUE, sep = ";"))
  
  patient_info <- source_file_months_df[source_file_months_df$study_id == study_id,]
  
  to_POSIXct_EU <- function(data) {force_tz(as.POSIXct(data, format="%d.%m.%Y %H:%M"), tz = "UTC")}
  to_POSIXct_US <- function(data) {force_tz(as.POSIXct(data, format="%d/%m/%Y %H:%M"), tz = "UTC")}
  
  t_start_m1 <- to_POSIXct_EU(patient_info$start_m1)
  t_end_m1 <- to_POSIXct_EU(patient_info$end_m1)
  t_start_m2 <-to_POSIXct_EU(patient_info$start_m2)
  t_end_m2 <- to_POSIXct_EU(patient_info$end_m2)
  t_start_m3 <- to_POSIXct_EU(patient_info$start_m3)
  t_end_m3 <- to_POSIXct_EU(patient_info$end_m3)
  t_start_m4 <-to_POSIXct_EU(patient_info$start_m4)
  t_end_m4 <- to_POSIXct_EU(patient_info$end_m4)
  t_start_m5 <- to_POSIXct_EU(patient_info$start_m5)
  t_end_m5 <- to_POSIXct_EU(patient_info$end_m5)
  t_start_m6 <-to_POSIXct_EU(patient_info$start_m6)
  t_end_m6 <- to_POSIXct_EU(patient_info$end_m6)
  
  df$Time <- to_POSIXct_US(df$Time)
  
  
  if (month == 1) {
    return(df[df$Time <= t_end_m1 & df$Time >= t_start_m1, ])
    
  } else if (month == 2) {
    return(df[df$Time <= t_end_m2 & df$Time >= t_start_m2, ])
    
  } else if (month == 3) {
    return(df[df$Time <= t_end_m3 & df$Time >= t_start_m3, ])
    
  } else if (month == 4) {
    return(df[df$Time <= t_end_m4 & df$Time >= t_start_m4, ])
    
  } else if (month == 5) {
    return(df[df$Time <= t_end_m5 & df$Time >= t_start_m5, ])
    
  } else if (month == 6) {
    return(df[df$Time <= t_end_m6 & df$Time >= t_start_m6, ])
    
  } else {
    print("Only month 1 to 6 exists.")
  }
  # }
}
