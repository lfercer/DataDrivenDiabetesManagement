# Data Driven Diabetes Management Course
Delivery of the project "Insulin Sensitivity, Lifestyle and Glucose Control Across the Menstrual Cycle in Women with Type 1 Diabetes"

Member: Laura Fernández Cerro

AIM 1:  Investigate changes in insulin sensitivity across the menstrual
cycle in women with type 1 diabetes by applying the Minimally-Invasive Oral Minimal Model (MI-
OMM)

AIM 2:  Explore whether women can be grouped by their cycle-related changes in activity outcomes
(steps, sleep score, RHR, HRV) and whether these groups differ in how their glycaemic control
changes across the cycle.


## Overview of the pipeline

The analysis has two parts that share the same study data:

- **AIM 1** (insulin sensitivity): scripts `11` → `17`, a chain of R and MATLAB scripts.
- **AIM 2** (lifestyle clusters): script `2_cluster_analysis.R`, in R.

```
## How to run

Run the scripts in numerical order. Each one reads the output of the previous one.

### AIM 1: insulin sensitivity

**1. `11_preprocess_meal_assessment_p....R`**
Builds one session per standardised meal test for each participant. It reads the baseline data (weight, age), the meal-test assessments, the CGM sensor type and the CGM, SMBG, basal rate and bolus data from the AID system. 


**2. `12_convert_JSON_to_mat.m`** and **`13_convert_subject_session.m`** `[check]`
Convert the JSON files into the `.mat` structure used by the MATLAB scripts (one file per participant, containing `ID`, `Demographics`, `Meal`, `CGM`, `SMBG`, `Pump`). Output: `Data/*.mat` (this folder must contain only data files).

**3. `14_Meal_detection.m`** (uses `data_extraction_fun.m` and `Calibrations.mat`)
Screens every meal of every participant and keeps those that can be used for model identification.
Main settings can be adjusted, at the top of the script.

**4. MI-OMM identification (not included)**
After meal detection, the Minimally-Invasive Oral Minimal Model (MI-OMM) is run to identify the model parameters of each accepted meal.This code is not uploaded to this repository because of intellectual property restrictions. The scripts in this repository therefore reproduce the data preparation, the meal selection and the downstream analysis, but not the identification itself.

**5. `15_plot_parameters.m`**
Run from the `Model_identification` folder. Loads all `results/res_b_*.mat` files and summarises the 12 parameters and their CVs per participant and per phase. A meal is considered identifiable if all parameters have CV < 100% (`cv_thr`). Output in `figures/`: `parameters_all_meals.csv`, `parameter_identifiability.csv`, `parameters_per_participant.png`, `parameters_boxplot_phase.png`, `parameters_CV.png`.

**6. `16_plot_weighted_residuals_identifiable.m`** `[check]`
Model assessment: mean ± SD of the weighted residuals over time in the identifiable meals.

**7. `17_metabolic_outcomes_analysis.m`** `[check]`
Computes, for the identifiable meals, insulin sensitivity SI, the normalised rate of glucose appearance NRa(t), gastric retention GR(t), the time to 50% gastric retention (TGR50%) and the area under NRa over 2 h (AURa,2h). It then compares early follicular (EF), periovulatory (PO) and mid-luteal (ML) phases with linear mixed-effects models.

### AIM 2: lifestyle clusters

**`2_cluster_analysis.R`**
Inputs : daily CGM glucose outcomes, daily insulin and carbohydrate outcomes, daily Garmin metrics (steps, sleep score, resting heart rate, HRV) and the menstrual cycle phase coding. For each participant and cycle, the daily values are averaged over EF and ML days and the change ML − EF is computed.

- Participants are clustered on the four z-standardised activity outcomes with k-means (`set.seed(123)`, 50 starts, k = 2–4, k chosen by average silhouette width).
- Changes in time in range (TIR, 3.9–10.0 mmol/L), time below range (TBR, < 3.9 mmol/L) and time above range (TAR, > 10.0 mmol/L) are then compared between clusters with Kruskal-Wallis tests (Holm-adjusted).

Output: `cluster_summary_EF_ML.png`, `cluster_glucose_change_EF_ML.png`, `cluster_glucose_tests.png`.

```
