#Autor: Laura Fernandez Cerro

rm(list = ls())
gc()

options(download.file.method = "wininet")


library(tidyverse)
library(rlang)
library(dplyr)
library(lubridate)
library(readxl)
library(plotly)
library(zoo)
library(tidyr)
library(htmlwidgets)
library(R.matlab)
library(jsonlite)


source("data_import_utils.R")

#' ============================================================================
#' 01_preprocess_meal_assessment_pre_MATLAB.R
#' ============================================================================
#' Step 0 of the MI-OMM pipeline: builds one JSON file per participant with
#' all standardised meal-test sessions, ready for MATLAB (Steps 1 and 2).
#'
#' INPUTS (per participant)
#'   - REDCap baseline file (';' separated): weight, height, BMI, age
#'   - REDCap assessments: assessment_date, intake_mmt_assessment (clock time
#'     of study-meal intake), mmt_carbs, redcap_event_name, comments
#'   - REDCap CGM-used file: cgm_study___1 = Dexcom G6, cgm_study___2 = FSL3
#'   - CamAPS export "4_<ID>_CamAPS_<yyyymmdd>.txt" with the tables
#'     Glucose_concentration [mmol/L], Insulin_bolus [U], Insulin_infusion
#'     (basal rate, U/h), Enteral_bolus (meal) [g CHO, pump entries],
#'     Fingerstick_glucose_concentration [mmol/L], Sensor_inserted
#'
#' OUTPUT
#'   <save_dir>/<NN>.json  (NN = participant number, 2 digits)
#'   {
#'     ID, cgm_device,
#'     Demographics {Age [yr], Weight [kg], Height [m], BMI [kg/m2], Sex},
#'     Sessions [ one element per meal test:
#'       cycle (1-3), phase ("EF","PO","ML"),
#'       CGM  {time [days], value [mg/dL]},
#'       SMBG {time [days], value [mg/dL]},
#'       Meal {time [days], type_num, type_name, carb [g], fat [g], protein [g]}
#'             (row 1 = study meal, type 1 "B"; further rows = pump-entered
#'              CHO, type 4 "S", carbohydrates only),
#'       Pump {time [days] (= CGM grid), value [U per CGM interval, basal+bolus],
#'             basal [U per interval], bolus [U per interval]},
#'       meta {event, meal_datetime, t0, comment, sensor_inserted_time,
#'             basal_prev [U/h], flag_extra_cho, flag_hypo_or_ext,
#'             ExtraCHO, NegCHO, Bolus (raw events)}
#'     ]
#'   }
#'
#' TIME CONVENTION
#'   All signals of a session share one clock: t = 0 at t0 = meal time - pre_h,
#'   expressed in days. The study meal therefore sits at pre_h/24, not at 0.
#'   MATLAB Step 2 adds the real start date (datenum). data_extraction_fun
#'   later re-references everything to the study meal.
#'
#' SETTINGS
#'   participant_list : participants processed (e.g. "MCM_01")
#'   pre_h, post_h    : hours exported before / after the study meal
#'   cho_tol_min      : pump CHO entries within +- this many minutes of the
#'                      recorded meal time are treated as the study meal
#'   tz_study         : "Europe/Zurich" (time zone of all timestamps)
#'   mmol_to_mgdl     : 18.016
#' ============================================================================

#' Basal rate (step function) -> insulin delivered per CGM interval
#'
#' @param basal_df  data frame with Time (POSIXct) and Rate [U/h]
#' @param grid_time POSIXct vector of CGM sample times (start of each interval)
#' @param t0,t_end  window start and end (POSIXct)
#' @return numeric vector, same length as grid_time: basal insulin [U] in
#'   [t_k, t_k+1). The last interval is closed with the median step, capped at
#'   t_end. The rate valid at t0 is the last rate set before t0.
#' @details The rate is integrated exactly (cumulative insulin, interpolated at
#'   the interval edges), so total basal insulin is conserved.

#' Bolus events -> insulin per CGM interval
#'
#' @param bolus_time  POSIXct vector of bolus times
#' @param bolus_units numeric vector of bolus doses [U]
#' @param grid_time   POSIXct vector of CGM sample times
#' @return numeric vector, same length as grid_time: bolus insulin [U] per
#'   interval. Each bolus is added to the interval containing it; a bolus
#'   before the first CGM sample goes to the first interval; boluses after the
#'   end of the last interval are dropped (the caller warns if units are lost).

#' Build one standardised session (one meal test)
#'
#' @param meal_row one row of meals_p: cycle, phase, redcap_event_name,
#'   meal_time (POSIXct), mmt_carbs, comment_assessment
#' @return list with the fields documented in the file header.
#' @details
#'   1. Window [meal - pre_h, meal + post_h]; t_day = days since t0.
#'   2. CGM, SMBG and boluses are cut to the window; the last sensor insertion
#'      before the window and any inside it are stored in meta.
#'   3. Pump CHO entries: |time - meal| <= cho_tol_min is the study meal.
#'      Negative entries (hypotreatment or extended bolus) set
#'      flag_hypo_or_ext. Entries outside the tolerance set flag_extra_cho and
#'      are added to Meal as type 4 "S" with carb = |value|; fat and protein
#'      are NA because they are unknown.
#'   4. Study-meal composition from the recorded carbs:
#'      12 g -> 12.4 g CHO / 10 g protein / 6.7 g fat;
#'      25 g -> 24.8 / 20 / 13.4; any other value keeps the carbs and sets
#'      protein and fat to NA (with a warning).
#'   5. Pump$value = basal + bolus per CGM interval (U).
#'   Warnings: lost bolus units, extra or negative CHO, unexpected carbs, and
#'   CGM coverage below 80 % (assumes 5 min sampling = 12 samples/h).


#0. SET PARTICIPANT ------------------



participant_list <- c("your_ID_list")



for(participant_ID in participant_list) {
  base_path <- " "
  
  #0.1. Demographics --------------
  demo_b <- read.csv(
    "your_file",
    sep = ";") %>%
    select(study_id, baseline_weight, height, baseline_bmi) %>% 
    filter(!is.na(baseline_weight))
  
  demo_age <- read.csv(
    "your_file",
    sep = ";") %>%
    select(study_id, age) %>% 
    filter(!is.na(age))

  
  #0.2. Meal assessments -------------------------
  
  meals <- read.csv("your_file")
  

  
  sensor_type <- read.csv("your_file") 
  # "cgm_study___1"   == 1 (Dexcom G6)         "cgm_study___2" == 1 (FSL3)
  
  
  #0.3. CGM - INSULIN DATA ----------------------
  wearables_dir <- file.path(
    base_path, participant_ID, "Data_Exports",
    paste0(participant_ID, "_Wearables_Exports")
  )
  
  camaps_files <- list.files(
    wearables_dir,
    pattern = paste0("^4_", participant_ID, "_CamAPS_\\d{8}\\.txt$"),
    full.names = TRUE
  )
  
  if (length(camaps_files) == 0) stop("No CamAPS file found in ", wearables_dir)
  if (length(camaps_files) > 1) message("Multiple CamAPS files found, using the latest.")
  
  source_file <- sort(camaps_files, decreasing = TRUE)[1]
  
  glucose_concentration <- load_df_from_source(source_file, "Glucose_concentration")
  insulin_bolus <- load_df_from_source(source_file, "Insulin_bolus")
  insulin_basal <- load_df_from_source(source_file, "Insulin_infusion")
  sensor_inserted <- load_df_from_source(source_file, "Sensor_inserted")
  cho <- load_df_from_source(source_file, "Enteral_bolus (meal)")
  
  
  
  #steps:
  #convert glucose conc to mg/dL (in glucose_concentration and smbg)
  #align on anchor t = 0 in 8h before the meal test
  #cut all data regarding Time, to 8h before meal test and 8h after meal test
  
  
  #1. PARTICIPANT-LEVEL INFO ----------------------------------------------------
  demo_p <- demo_df %>% filter(study_id == participant_ID)
  
  Demographics <- list(
    Age = demo_p$age,
    Weight = demo_p$baseline_weight,        # kg
    Height = demo_p$height / 100,           # cm -> m
    BMI    = demo_p$baseline_bmi,           # kg/m2
    Sex    = 1
  )
  
  sensor_p <- sensor_type %>% filter(study_id == participant_ID)
  cgm_device <- case_when(
    any(sensor_p$cgm_study___1 == 1, na.rm = TRUE) ~ "Dexcom G6",
    any(sensor_p$cgm_study___2 == 1, na.rm = TRUE) ~ "FSL3",
    TRUE ~ NA_character_
  )
  
  
  #2. PARSE TIMES + UNITS ---------------------------------------------------------
  tz_study <- "Europe/Zurich"
  mmol_to_mgdl <- 18.016
  
  parse_time <- function(x) dmy_hm(x, tz = tz_study)
  
  glucose_concentration <- glucose_concentration %>%
    mutate(Time = parse_time(Time),
           value_mgdl = conc * mmol_to_mgdl)
  
  #remove duplications
  glucose_concentration <- glucose_concentration[!duplicated(glucose_concentration$Time), ]
  
  smbg <- smbg %>%
    mutate(Time = parse_time(Time),
           value_mgdl = conc * mmol_to_mgdl)
  
  sensor_inserted <- sensor_inserted %>%
    mutate(Time = parse_time(Time))
    
  
  insulin_basal <- insulin_basal %>%
    select(Time, Rate) %>%                  # drops the unnamed "R" column
    mutate(Time = parse_time(Time))
  
  #remove duplications
  insulin_basal <- insulin_basal[!duplicated(insulin_basal$Time, fromLast = TRUE), ]
  
  insulin_bolus <- insulin_bolus %>%
    rename(units = Bolus) %>%     # <- replace Amount with the real column name
    mutate(
      Time  = parse_time(Time),
      units = as.numeric(gsub("[^0-9.]", "", units))
    ) %>%
    filter(!is.na(Time), !is.na(units))
  
  cho <- cho %>%
    rename(carbs = CHO) %>%
    mutate(
      Time  = parse_time(Time),
      carbs = as.numeric(gsub("[^0-9.-]", "", carbs))   
    ) %>%
    filter(!is.na(Time), !is.na(carbs))
  
  cho_tol_min <- 20  # CHO entries within +-20 min of the recorded meal = the study meal
  
  #3. MEAL TESTS FOR THIS PARTICIPANT ---------------------------------------------
  participant_num <- as.numeric(sub("MCM_", "", participant_ID))
  
  if (participant_num >= 50) {
    pattern_event <- "^assessment_(ef|po|ml)_cycl_arm_2([bcd]?)$"
  } else {
    pattern_event <- "^assessment_(ef|po|ml)_cycl_arm_1([bcd]?)$"
  }
  
  meals_p <- meals %>%
    filter(study_id == participant_ID, !is.na(mmt_carbs), !is.na(intake_mmt_assessment)) %>%
    mutate(
      meal_time = ymd_hm(paste(assessment_date, intake_mmt_assessment), tz = tz_study),
      
      phase_chr  = str_match(redcap_event_name, pattern_event)[, 2],
      suffix_chr = str_match(redcap_event_name, pattern_event)[, 3],
      
      ID    = participant_num,                      # same for all tests of this participant
      phase = toupper(phase_chr),                   # "EF", "PO", "ML"
      cycle = case_when(suffix_chr == ""  ~ 1,
                        suffix_chr == "b" ~ 2,
                        suffix_chr == "c" ~ 3,
                        suffix_chr == "d" ~ 4)
    ) %>%
    arrange(cycle, match(phase, c("EF", "PO", "ML"))) %>%
    select(ID, cycle, phase, redcap_event_name, meal_time, mmt_carbs, comment_assessment)
  
  # Checks
  if (any(is.na(meals_p$cycle) | is.na(meals_p$phase))) stop("Unrecognised event name(s): ",
                                                             paste(unique(meals_p$redcap_event_name[is.na(meals_p$cycle) | is.na(meals_p$phase)]), collapse = ", "))
  if (any(duplicated(meals_p[, c("cycle", "phase")]))) warning("Duplicate cycle/phase combination(s) for ", participant_ID)
  if (nrow(meals_p) != 9) warning(participant_ID, " has ", nrow(meals_p), " meal tests (expected 9)")
  
  print(meals_p)
  
  
  #4. FUNCTION: ANCHOR AND CUT [t0 = meal - 8h, window = -8h ... +8h] -------------
  
  pre_h  <- 6
  post_h <- 6
  
  # Basal rate (U/h, step function) -> insulin in U per CGM sample interval [t_k, t_k+1)
  rate_to_units_on_grid <- function(basal_df, grid_time, t0, t_end) {
    
    prev   <- basal_df %>% filter(Time < t0) %>% slice_tail(n = 1)
    inside <- basal_df %>% filter(Time >= t0, Time <= t_end)
    
    # Step table starting exactly at t0 (inside rows win if one sits exactly on t0)
    steps <- bind_rows(inside,
                       tibble(Time = t0, Rate = if (nrow(prev)) prev$Rate else NA_real_)) %>%
      arrange(Time) %>%
      distinct(Time, .keep_all = TRUE)
    
    if (is.na(steps$Rate[1])) {
      warning("No basal rate known before t0; back-filling with first rate in window")
      steps <- tidyr::fill(steps, Rate, .direction = "up")
    }
    
    th     <- as.numeric(difftime(steps$Time, t0, units = "hours"))
    th_end <- as.numeric(difftime(t_end,      t0, units = "hours"))
    th_all <- c(th, th_end)
    cum_U  <- c(0, cumsum(steps$Rate * diff(th_all)))      # cumulative insulin [U]
    F_cum  <- approxfun(th_all, cum_U, rule = 2)
    
    grid_h <- as.numeric(difftime(grid_time, t0, units = "hours"))
    edges  <- c(grid_h, min(tail(grid_h, 1) + median(diff(grid_h)), th_end))
    
    diff(F_cum(edges))                                      # U per CGM sample
  }
  
  # Bolus (U, discrete events) -> insulin in U per CGM sample interval [t_k, t_k+1)
  bolus_to_grid <- function(bolus_time, bolus_units, grid_time) {
    out <- numeric(length(grid_time))
    if (length(bolus_time) == 0) return(out)
    
    idx <- findInterval(as.numeric(bolus_time), as.numeric(grid_time))
    idx[idx == 0] <- 1   # bolus between t0 and the first CGM sample -> first bin
    
    # bolus after the last bin's end (last sample + median step) is dropped
    last_end <- as.numeric(tail(grid_time, 1)) + median(diff(as.numeric(grid_time)))
    keep <- as.numeric(bolus_time) <= last_end
    
    for (i in which(keep)) out[idx[i]] <- out[idx[i]] + bolus_units[i]
    out
  }
  
  build_session <- function(meal_row) {
    
    tag <- paste0(meal_row$phase, " cycle ", meal_row$cycle)
    
    
    t0    <- meal_row$meal_time - hours(pre_h)
    t_end <- meal_row$meal_time + hours(post_h)
    
    to_day <- function(x) as.numeric(difftime(x, t0, units = "days"))
    cut_window <- function(df) df %>%
      filter(Time >= t0, Time <= t_end) %>%
      mutate(t_day = to_day(Time))
    
    # Keep the last sensor insertion before the session window,
    # plus any new insertions occurring within the session window.
    sensor_inserted_w <- bind_rows(
      sensor_inserted %>%
        filter(Time < t0) %>%
        slice_tail(n = 1),
      
      sensor_inserted %>%
        filter(Time >= t0, Time <= t_end)
    ) %>%
      arrange(Time) %>%
      distinct(Time)
    
    cgm_w   <- cut_window(glucose_concentration)
    smbg_w  <- cut_window(smbg)
    basal_w <- cut_window(insulin_basal)
    bolus_w <- cut_window(insulin_bolus) 
    
    cho_w <- cut_window(cho) %>%
      mutate(min_from_meal = as.numeric(difftime(Time, meal_row$meal_time, units = "mins")),
             is_study_meal = abs(min_from_meal) <= cho_tol_min)
    
    cho_neg          <- cho_w %>% filter(carbs < 0)
    flag_hypo_or_ext <- nrow(cho_neg) > 0
    cho_extra        <- cho_w %>% filter(carbs > 0, !is_study_meal)
    flag_extra_cho   <- nrow(cho_extra) > 0
    
    if (!any(cho_w$is_study_meal & cho_w$carbs > 0))
      message("No CHO entry near the meal in the pump for ", tag)
   
    if (flag_hypo_or_ext)
      warning("Negative CHO (hypotreatment or extended bolus?) in ", tag, ": ",
              paste0(cho_neg$carbs, " g @ ", round(cho_neg$min_from_meal), " min", collapse = "; "))
    if (flag_extra_cho)
      warning("Extra positive CHO outside meal tolerance in ", tag, ": ",
              paste0(cho_extra$carbs, " g @ ", round(cho_extra$min_from_meal), " min", collapse = "; "))
    if (!any(cho_w$is_study_meal))
      message("No CHO entry near the meal in the pump for ", tag)
    
    
    
    # Macros: map the recorded carbs to the actual meal composition
    carb_raw <- meal_row$mmt_carbs
    macros <- if (isTRUE(near(carb_raw, 25))) {
      list(carb = 24.8, protein = 20, fat = 13.4)
    } else if (isTRUE(near(carb_raw, 12))) {
      list(carb = 12.4, protein = 10, fat = 6.7)
    } else {
      warning("Unexpected mmt_carbs = ", carb_raw, " (", meal_row$phase, " cycle ",
              meal_row$cycle, "): keeping carbs, protein/fat = NA")
      list(carb = carb_raw, protein = NA_real_, fat = NA_real_)
    }
    
    extra_meals <- cho_w %>%
      filter(!is_study_meal, carbs != 0) %>%
      transmute(time = t_day, type_num = 4, type_name = "S",
                carb = abs(carbs), fat = NA_real_, protein = NA_real_)
    
    meal_tbl <- bind_rows(
      tibble(time = to_day(meal_row$meal_time), type_num = 1, type_name = "B",
             carb = macros$carb, fat = macros$fat, protein = macros$protein),
      extra_meals
    ) %>% arrange(time)  
    
    basal_prev <- insulin_basal %>% filter(Time < t0) %>% slice_tail(n = 1)
    basal_U <- rate_to_units_on_grid(insulin_basal, cgm_w$Time, t0, t_end)
    bolus_U <- bolus_to_grid(bolus_w$Time, bolus_w$units, cgm_w$Time)
    pump_U  <- basal_U + bolus_U
    stopifnot(length(pump_U) == nrow(cgm_w))
    
    if (!isTRUE(all.equal(sum(bolus_U), sum(bolus_w$units))))
      warning("Bolus units lost when gridding for ", meal_row$phase, " cycle ", meal_row$cycle)
    
  
    
    if (nrow(cgm_w) < 0.8 * (pre_h + post_h) * 12)
      warning("Low CGM coverage for ", meal_row$phase, " cycle ", meal_row$cycle,
              ": ", nrow(cgm_w), " samples")

    
    list(
      cycle = meal_row$cycle,
      phase = meal_row$phase,
      CGM  = list(time = cgm_w$t_day,  value = cgm_w$value_mgdl),
      SMBG = list(time = smbg_w$t_day, value = smbg_w$value_mgdl),
      Meal = list(
        time      = I(meal_tbl$time),
        type_num  = I(meal_tbl$type_num),
        type_name = I(meal_tbl$type_name),
        carb      = I(meal_tbl$carb),
        fat       = I(meal_tbl$fat),
        protein   = I(meal_tbl$protein)
      ),
      Pump  = list(time = cgm_w$t_day, value = pump_U,       # basal + bolus [U per CGM sample]
                   basal = basal_U, bolus = bolus_U),
      meta = list(event = meal_row$redcap_event_name,
                  meal_datetime = format(meal_row$meal_time),
                  t0 = format(t0),
                  comment = meal_row$comment_assessment,
                  sensor_inserted_time = format(
                    sensor_inserted_w$Time,
                    format = "%Y-%m-%d %H:%M:%S",
                    tz = tz_study),
                  basal_prev = basal_prev$Rate,
                  flag_extra_cho   = flag_extra_cho,
                  flag_hypo_or_ext = flag_hypo_or_ext,
                  ExtraCHO = list(time          = I(cho_extra$t_day),
                                  min_from_meal = I(cho_extra$min_from_meal),
                                  carbs         = I(cho_extra$carbs)),
                  NegCHO   = list(time          = I(cho_neg$t_day),
                                  min_from_meal = I(cho_neg$min_from_meal),
                                  carbs         = I(cho_neg$carbs)),
                  Bolus = list(time = I(bolus_w$t_day),        # raw events, for checking
                               value = I(bolus_w$units)))
    )
  }
  
  #5. ONE SUBJECT, ALL SESSIONS INSIDE ---------------------------------------------
  sessions <- lapply(seq_len(nrow(meals_p)), function(i) build_session(meals_p[i, ]))
  names(sessions) <- sprintf("c%d_%s", meals_p$cycle, meals_p$phase)   # c1_EF, c1_PO, c1_ML, c2_EF, ...
  
  subject <- list(
    ID           = participant_num,      
    Demographics = Demographics,
    cgm_device   = cgm_device,
    Sessions     = sessions
  )
  
  

  save_dir <- "your_directory"
  dir.create(save_dir, recursive = TRUE, showWarnings = FALSE)
  
  file_stem <- sprintf("%02d", subject$ID)      # e.g. "04"
  

  clean_for_mat <- function(x) {
    if (is.list(x)) {
      lapply(x, clean_for_mat)
    } else if (is.character(x)) {
      x[is.na(x)] <- ""
      x
    } else {
      x
    }
  }
  
  
  
  
  # Sessions as an unnamed list -> becomes a struct ARRAY Sessions(i) in MATLAB
  subject_out <- subject
  subject_out$Sessions <- unname(subject$Sessions)
  
  write_json(
    subject_out,
    file.path(save_dir, paste0(file_stem, ".json")),
    auto_unbox = TRUE,    # scalars stay scalars, not 1-element arrays
    na = "null",          # NA -> null -> NaN in MATLAB
    digits = NA,          # full precision (important for time in days)
    pretty = FALSE
  )
} 

#For report DDM:
n_DG6 <- sensor_type %>%
  filter(cgm_study___1 == '1')

setdiff(n_DG6$study_id, participant_list)
