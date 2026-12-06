
rm(list = ls())
gc()

options(download.file.method = "wininet")

library(tidyverse) 
library(ggplot2)
library(patchwork)
library(cluster)   
library(factoextra)


#0. Load data -----------------------------

#Load dataframe with TIR, TAR, TBR per day
mcm_glu <- read.csv("your_dataframe")%>%
  filter(!(participant_id == "MCM_01" & cycle_number %in% c(2, 3))) %>% #exclusion of anovulatory cycle
  filter(!(participant_id == "MCM_58" & cycle_number == 3)) %>%
  filter(participant_id != "MCM_07" ) %>% #exclusion due to PMOS
  filter(!(participant_id == "MCM_59" & cycle_number == 3)) %>%
  filter(!(participant_id == "MCM_17" & cycle_number %in% c(1, 2)))



#read Processed Garmin Data 
garmin_df <- read.csv("your_dataframe") %>%
  select("participant_id"               ,        "calendar_date"      ,                    "steps",
         "sleep_score",
         "resting_heart_rate_bpm",
         "hrv_avg_ms")

#mapping table

#Load file from Mira values, so we can match timestamps to cycle days
mapping_mcm <- read.csv("your_dataframe")

# EXTRACT MAPPING TABLE
mapping_table <- mapping_mcm %>%
  select(participant_ID, cycle_number,X_date, cycle_number, cycle_day_forward, cycle_day_backward, scaled_ovcycleday) %>%
  rename(date = X_date)

# mapping_table$date is just a calendar date, no timezone concerns there
mapping_table <- mapping_table %>%
  mutate(date = as.Date(date , tz = "Europe/Zurich"))

# Remove the 4 duplications coming from duplications in hormone measurements
# Count how many rows are exact duplicates (all columns identical)
sum(duplicated(mapping_table))

# View the duplicate rows themselves (excludes the first occurrence, shows repeats)
mapping_table[duplicated(mapping_table), ]

# View ALL rows involved in duplication (including the first occurrence of each dup set)
mapping_table[duplicated(mapping_table) | duplicated(mapping_table, fromLast = TRUE), ]

#remove the duplications
mapping_table <- mapping_table[!duplicated(mapping_table), ]


phases_df <- read.csv("G:\\UDEM_Research\\PI_Bally\\MCM_Loop\\Content\\Source Data\\Quality_check\\Coding_Menstrual_Cycle\\all_participants_clean_phases_20260830.csv", sep = ';') 



#Align on time format to be able to match
garmin_df <- garmin_df %>%
  mutate(
    date = as.Date(calendar_date, tz = "Europe/Zurich"))

# Join on participant id + date
garmin_annot <- garmin_df %>%
  left_join(
    mapping_table,
    by = c("participant_id" = "participant_ID", "date" = "date"),
    relationship = "many-to-one"
  )


#per participant, do the average per phase EF and ML, and compute the change from EF to ML------------------------



#1. Assign phase to each Garmin day -------------

# Clean phases_df column name to match the other tables
phases_df <- phases_df %>%
  rename(participant_id = participant_ID)

garmin_phase <- garmin_annot %>%
  left_join(phases_df, by = c("participant_id", "cycle_number")) %>%
  mutate(
    phase = case_when(
      !is.na(start_EF) & cycle_day_forward >= start_EF & cycle_day_forward <= end_EF ~ "EF",
      !is.na(start_PO) & cycle_day_forward >= start_PO & cycle_day_forward <= end_PO ~ "PO",
      !is.na(start_ML) & cycle_day_forward >= start_ML & cycle_day_forward <= end_ML ~ "ML",
      TRUE ~ NA_character_
    )
  ) %>%
  filter(!is.na(phase))

#2. Average per participant, cycle, and phase ---------------

metrics <- c("steps", "sleep_score", "resting_heart_rate_bpm", "hrv_avg_ms")

phase_means_cycle <- garmin_phase %>%
  filter(phase %in% c("EF", "ML")) %>%
  group_by(participant_id, cycle_number, Anovulatory, phase) %>%
  summarise(
    across(all_of(metrics), ~ mean(.x, na.rm = TRUE)),
    n_days = n(),
    .groups = "drop"
  ) %>%
  # mean(NA only) returns NaN -> convert to NA
  mutate(across(all_of(metrics), ~ ifelse(is.nan(.x), NA, .x)))

#3. Change from EF to ML (ML - EF) -----------------

# Per cycle
change_cycle <- phase_means_cycle %>%
  select(-n_days) %>%
  pivot_wider(
    names_from = phase,
    values_from = all_of(metrics),
    names_glue = "{.value}_{phase}"
  ) %>%
  mutate(
    steps_change      = steps_ML - steps_EF,
    sleep_score_change = sleep_score_ML - sleep_score_EF,
    rhr_change        = resting_heart_rate_bpm_ML - resting_heart_rate_bpm_EF,
    hrv_change        = hrv_avg_ms_ML - hrv_avg_ms_EF
  )

# Per participant (average across cycles, ovulatory cycles only has ML defined anyway)
change_participant <- change_cycle %>%
  group_by(participant_id) %>%
  summarise(
    across(c(steps_change, sleep_score_change, rhr_change, hrv_change),
           ~ mean(.x, na.rm = TRUE)),
    n_cycles = sum(!is.na(steps_change) | !is.na(rhr_change)),
    .groups = "drop"
  ) %>%
  mutate(across(where(is.numeric), ~ ifelse(is.nan(.x), NA, .x)))

#4. Checks ---------------

# Days per phase per cycle (watch for very low counts)
phase_means_cycle %>% select(participant_id, cycle_number, phase, n_days) %>% 
  arrange(n_days) %>% head(10)

# Cycles with no ML (anovulatory) drop out of the change calculation automatically
change_cycle %>% filter(is.na(steps_change))

#5. Quick plot (paired EF vs ML per participant) 

plot_long <- phase_means_cycle %>%
  group_by(participant_id, phase) %>%
  summarise(across(all_of(metrics), ~ mean(.x, na.rm = TRUE)), .groups = "drop") %>%
  pivot_longer(all_of(metrics), names_to = "metric", values_to = "value") %>%
  mutate(phase = factor(phase, levels = c("EF", "ML")))

ggplot(plot_long, aes(phase, value, group = participant_id)) +
  geom_line(alpha = 0.4) +
  geom_point() +
  stat_summary(aes(group = 1), fun = mean, geom = "line",
               color = "red", linewidth = 1.2) +
  facet_wrap(~ metric, scales = "free_y") +
  theme_minimal()


# CLUSTERING ------------------------------------------

change_vars <- c("steps_change", "sleep_score_change", "rhr_change", "hrv_change")

clust_df <- change_participant %>%
  select(participant_id, all_of(change_vars))

# How many participants have missing values?
colSums(is.na(clust_df[change_vars]))

# Complete cases only (k-means can't handle NA)
clust_cc <- clust_df %>% drop_na()
nrow(clust_cc)  # report this: participants dropped = nrow(clust_df) - nrow(clust_cc)

# Standardize: the variables are on very different scales (steps vs bpm)
X <- clust_cc %>%
  select(all_of(change_vars)) %>%
  scale()
rownames(X) <- clust_cc$participant_id

#5. Choose a small k -----------------------------

set.seed(123)
sil_k <- map_dfr(2:4, function(k) {
  km <- kmeans(X, centers = k, nstart = 50)
  tibble(k = k,
         avg_sil = mean(silhouette(km$cluster, dist(X))[, "sil_width"]),
         tot_withinss = km$tot.withinss)
})
sil_k   # higher silhouette = better separation

best_k <- sil_k$k[which.max(sil_k$avg_sil)]
sil_k$avg_sil

#6. Final k-means -----------------------------

set.seed(123)
km_final <- kmeans(X, centers = best_k, nstart = 50)

clust_cc <- clust_cc %>%
  mutate(cluster = factor(km_final$cluster))

# Sanity check: hierarchical (Ward) clustering with the same k
hc <- hclust(dist(X), method = "ward.D2")
plot(hc, cex = 0.7)
rect.hclust(hc, k = best_k)
table(kmeans = km_final$cluster, ward = cutree(hc, k = best_k))

#7. Profile the clusters -----------------------------

# Mean change per cluster (original units, interpretable)
cluster_profile <- clust_cc %>%
  group_by(cluster) %>%
  summarise(n = n(),
            across(all_of(change_vars), ~ mean(.x), .names = "{.col}_mean"),
            .groups = "drop")
cluster_profile

# Same in z-scores, to see which variables drive each cluster
as_tibble(km_final$centers) %>%
  mutate(cluster = factor(1:best_k)) %>%
  pivot_longer(-cluster, names_to = "variable", values_to = "z_mean") %>%
  ggplot(aes(variable, z_mean, fill = cluster)) +
  geom_col(position = "dodge") +
  geom_hline(yintercept = 0) +
  coord_flip() +
  theme_minimal() +
  labs(y = "Cluster mean (z-score of EF→ML change)", x = NULL)

#8. Visualize in 2D (PCA) -----------------------------

fviz_cluster(km_final, data = X, repel = TRUE, ggtheme = theme_minimal())

#9. Cluster membership table -----------------------------

clust_cc %>% select(participant_id, cluster) %>% arrange(cluster)



#10. Cluster summary plot -----------------------------

# Readable labels
var_labels <- c(
  steps_change       = "Steps (ML - EF)",
  sleep_score_change = "Sleep score (ML - EF)",
  rhr_change         = "Resting HR, bpm (ML - EF)",
  hrv_change         = "HRV, ms (ML - EF)"
)

# Cluster labels with n
cluster_n <- clust_cc %>% count(cluster) %>%
  mutate(cluster_lab = paste0("Cluster ", cluster, "\n(n = ", n, ")"))

plot_df <- clust_cc %>%
  left_join(cluster_n, by = "cluster") %>%
  pivot_longer(all_of(change_vars), names_to = "variable", values_to = "change") %>%
  mutate(variable = factor(variable, levels = names(var_labels), labels = var_labels))

# Panel A: standardized cluster centers (heatmap)
centers_df <- as_tibble(km_final$centers) %>%
  mutate(cluster = factor(1:best_k)) %>%
  left_join(cluster_n, by = "cluster") %>%
  pivot_longer(all_of(change_vars), names_to = "variable", values_to = "z") %>%
  mutate(variable = factor(variable, levels = names(var_labels), labels = var_labels))

pA <- ggplot(centers_df, aes(cluster_lab, variable, fill = z)) +
  geom_tile(color = "white") +
  geom_text(aes(label = sprintf("%.2f", z)), size = 3.5) +
  scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B",
                       midpoint = 0, name = "Mean\nz-score") +
  labs(title = "A. Cluster profile (standardized)", x = NULL, y = NULL) +
  theme_minimal() +
  theme(panel.grid = element_blank())

# Panel B: raw changes per cluster 
cl_cols <- c("1" = "#6A3D9A",   
             "2" = "#E377C2",   
             "3" = "#7F7F7F")   

pB <- ggplot(plot_df, aes(cluster_lab, change, fill = cluster)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey40") +
  geom_boxplot(alpha = 0.4, outlier.shape = NA, width = 0.6) +
  geom_jitter(width = 0.12, size = 1.8, alpha = 0.8) +
  stat_summary(fun = mean, geom = "point", shape = 23, size = 3.5,
               fill = "white", color = "black") +
  facet_wrap(~ variable, scales = "free_y", nrow = 1) +
  scale_fill_manual(values = cl_cols) +
  labs(title = "B. Raw EF to ML change by cluster (diamond = mean)",
       x = NULL, y = "Change (ML - EF)") +
  theme_minimal() +
  theme(legend.position = "none",
        strip.text = element_text(face = "bold"))

# Combine
summary_plot <- pA / pB + plot_layout(heights = c(1, 1.3))
summary_plot

ggsave("cluster_summary_EF_ML.png", summary_plot,
       width = 12, height = 8, dpi = 300)

#11. Glucose change EF -> ML -----------------------------

glu_metrics <- c("in_range_percentage_3.9_10.0",
                 "hypo_percentage_b3.9",
                 "hyper_percentage_ab10")

# Assign phases from phases_df (same definition as for Garmin, based on cycle_day_forward)
glu_phase <- mcm_glu %>%
  left_join(phases_df, by = c("participant_id", "cycle_number")) %>%
  mutate(
    phase = case_when(
      !is.na(start_EF) & cycle_day_forward >= start_EF & cycle_day_forward <= end_EF ~ "EF",
      !is.na(start_PO) & cycle_day_forward >= start_PO & cycle_day_forward <= end_PO ~ "PO",
      !is.na(start_ML) & cycle_day_forward >= start_ML & cycle_day_forward <= end_ML ~ "ML",
      TRUE ~ NA_character_
    )
  ) %>%
  filter(phase %in% c("EF", "ML"))

# Check: does this agree with the existing cycle_phase column?
table(existing = glu_phase$cycle_phase, new = glu_phase$phase, useNA = "ifany")

# Mean per participant, cycle, phase
glu_means_cycle <- glu_phase %>%
  group_by(participant_id, cycle_number, phase) %>%
  summarise(across(all_of(glu_metrics), ~ mean(.x, na.rm = TRUE)),
            n_days = sum(!is.na(.data[[glu_metrics[1]]])),
            .groups = "drop") %>%
  mutate(across(all_of(glu_metrics), ~ ifelse(is.nan(.x), NA, .x)))

# Change per cycle (ML - EF)
glu_change_cycle <- glu_means_cycle %>%
  select(-n_days) %>%
  pivot_wider(names_from = phase,
              values_from = all_of(glu_metrics),
              names_glue = "{.value}_{phase}") %>%
  mutate(
    tir_change   = `in_range_percentage_3.9_10.0_ML` - `in_range_percentage_3.9_10.0_EF`,
    hypo_change  = `hypo_percentage_b3.9_ML`         - `hypo_percentage_b3.9_EF`,
    hyper_change = `hyper_percentage_ab10_ML`        - `hyper_percentage_ab10_EF`
  )

# Per participant (average across cycles)
glu_change_participant <- glu_change_cycle %>%
  group_by(participant_id) %>%
  summarise(across(c(tir_change, hypo_change, hyper_change), ~ mean(.x, na.rm = TRUE)),
            .groups = "drop") %>%
  mutate(across(where(is.numeric), ~ ifelse(is.nan(.x), NA, .x)))

#12. Join clusters -----------------------------

glu_clust <- clust_cc %>%
  select(participant_id, cluster) %>%
  inner_join(glu_change_participant, by = "participant_id")

glu_vars <- c("tir_change", "hypo_change", "hyper_change")

# Who is missing glucose data?
setdiff(clust_cc$participant_id, glu_clust$participant_id)

#13. Descriptive comparison -----------------------------

glu_summary <- glu_clust %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  group_by(variable, cluster) %>%
  summarise(n = sum(!is.na(change)),
            mean = mean(change, na.rm = TRUE),
            sd = sd(change, na.rm = TRUE),
            median = median(change, na.rm = TRUE),
            q1 = quantile(change, 0.25, na.rm = TRUE),
            q3 = quantile(change, 0.75, na.rm = TRUE),
            .groups = "drop")
glu_summary

#14. Statistical tests (non-parametric, small n) -----------------------------

kw_results <- map_dfr(glu_vars, function(v) {
  kt <- kruskal.test(glu_clust[[v]] ~ glu_clust$cluster)
  tibble(variable = v, chi2 = unname(kt$statistic),
         df = unname(kt$parameter), p = kt$p.value)
}) %>%
  mutate(p_adj_holm = p.adjust(p, method = "holm"))
kw_results

# Post-hoc pairwise comparisons (only meaningful if > 2 clusters)
if (best_k > 2) {
  walk(glu_vars, function(v) {
    cat("\n", v, "\n")
    print(pairwise.wilcox.test(glu_clust[[v]], glu_clust$cluster,
                               p.adjust.method = "holm", exact = FALSE))
  })
}

# Is the change within each cluster different from zero?
within_cluster <- glu_clust %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  group_by(variable, cluster) %>%
  summarise(p_signed_rank = if (sum(!is.na(change)) >= 3)
    wilcox.test(change, mu = 0, exact = FALSE)$p.value else NA_real_,
    .groups = "drop")
within_cluster

#15. Plot -----------------------------

glu_labels <- c(tir_change   = "TIR 3.9-10.0 (% pts, ML - EF)",
                hypo_change  = "Time <3.9 (% pts, ML - EF)",
                hyper_change = "Time >10.0 (% pts, ML - EF)")

glu_plot_df <- glu_clust %>%
  left_join(cluster_n, by = "cluster") %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  mutate(variable = factor(variable, levels = names(glu_labels), labels = glu_labels))

glu_plot <- ggplot(glu_plot_df, aes(cluster_lab, change, fill = cluster)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey40") +
  geom_boxplot(alpha = 0.4, outlier.shape = NA, width = 0.6) +
  geom_jitter(width = 0.12, size = 1.8, alpha = 0.8) +
  stat_summary(fun = mean, geom = "point", shape = 23, size = 3.5,
               fill = "white", color = "black") +
  facet_wrap(~ variable, scales = "free_y", nrow = 1) +
  scale_fill_manual(values = cl_cols) +
  labs(title = "Glycemic change from EF to ML by Garmin-based cluster",
       x = NULL, y = "Change (percentage points)") +
  theme_minimal() +
  theme(legend.position = "none", strip.text = element_text(face = "bold"))
glu_plot

ggsave("cluster_glucose_change_EF_ML.png", glu_plot, width = 12, height = 5, dpi = 300)

#16. Do clusters differ in glucose change? -----------------------------

glu_vars <- c("tir_change", "hypo_change", "hyper_change")

test_results <- map_dfr(glu_vars, function(v) {
  d <- glu_clust %>% filter(!is.na(.data[[v]]))
  n <- nrow(d)
  
  kt <- kruskal.test(d[[v]] ~ d$cluster)
  an <- summary(aov(d[[v]] ~ d$cluster))[[1]]
  
  tibble(
    variable   = v,
    n          = n,
    kw_H       = unname(kt$statistic),
    df         = unname(kt$parameter),
    p_kw       = kt$p.value,
    eps_sq     = unname(kt$statistic) / (n - 1),   # effect size (0-1)
    p_anova    = an$`Pr(>F)`[1]                    # parametric check
  )
}) %>%
  mutate(p_kw_holm = p.adjust(p_kw, method = "holm"))

test_results

# Post-hoc pairwise (only if more than 2 clusters, and only if KW is significant)
if (best_k > 2) {
  walk(glu_vars, function(v) {
    cat("\n---", v, "---\n")
    print(pairwise.wilcox.test(glu_clust[[v]], glu_clust$cluster,
                               p.adjust.method = "holm", exact = FALSE))
  })
}

# Plot with p-values in the facet labels
p_lab <- test_results %>%
  mutate(label = paste0(glu_labels[variable],
                        "\nKW p = ", signif(p_kw, 2),
                        " (Holm ", signif(p_kw_holm, 2), ")",
                        ", ε² = ", round(eps_sq, 2))) %>%
  select(variable, label)

glu_plot2 <- glu_clust %>%
  left_join(cluster_n, by = "cluster") %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  left_join(p_lab, by = "variable") %>%
  ggplot(aes(cluster_lab, change, fill = cluster)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey40") +
  geom_boxplot(alpha = 0.4, outlier.shape = NA, width = 0.6) +
  geom_jitter(width = 0.12, size = 1.8, alpha = 0.8) +
  stat_summary(fun = mean, geom = "point", shape = 23, size = 3.5,
               fill = "white", color = "black") +
  facet_wrap(~ label, scales = "free_y", nrow = 1) +
  scale_fill_manual(values = cl_cols) +
  labs(x = NULL, y = "Change ML - EF (percentage points)") +
  theme_minimal() +
  theme(legend.position = "none", strip.text = element_text(face = "bold", size = 9))
glu_plot2

ggsave("cluster_glucose_tests.png", glu_plot2, width = 12, height = 5, dpi = 300)




#17. Distribution checks -----------------------------
glu_long <- glu_clust %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  filter(!is.na(change)) %>%
  mutate(variable = factor(variable, levels = names(glu_labels), labels = glu_labels))

# a) visual: histograms and QQ plots per cluster
p_hist <- ggplot(glu_long, aes(change, fill = cluster)) +
  geom_histogram(bins = 10, colour = "white", alpha = 0.8) +
  facet_grid(cluster ~ variable, scales = "free") +
  scale_fill_manual(values = cl_cols) + theme_minimal() + theme(legend.position = "none")
p_qq <- ggplot(glu_long, aes(sample = change, colour = cluster)) +
  stat_qq() + stat_qq_line() +
  facet_grid(cluster ~ variable, scales = "free") +
  scale_colour_manual(values = cl_cols) + theme_minimal() + theme(legend.position = "none")
ggsave("dist_hist.png", p_hist, width = 11, height = 7, dpi = 300)
ggsave("dist_qq.png",   p_qq,   width = 11, height = 7, dpi = 300)

# b) numeric: normality, skewness, equal spread
norm_tab <- glu_long %>%
  group_by(variable, cluster) %>%
  summarise(n = n(),
            skew = mean(((change - mean(change)) / sd(change))^3),
            shapiro_p = if (n() >= 3) shapiro.test(change)$p.value else NA_real_,
            .groups = "drop")
norm_tab

var_tab <- glu_long %>%
  group_by(variable) %>%
  summarise(fligner_p = fligner.test(change ~ cluster)$p.value, .groups = "drop")
var_tab

# c) sensitivity: ANOVA with permutation p-value (no normality assumption)
perm_p <- function(y, g, B = 5000) {
  set.seed(1)
  obs  <- summary(aov(y ~ g))[[1]]$`F value`[1]
  perm <- replicate(B, summary(aov(y ~ sample(g)))[[1]]$`F value`[1])
  mean(perm >= obs)
}
perm_tab <- glu_clust %>%
  pivot_longer(all_of(glu_vars), names_to = "variable", values_to = "change") %>%
  filter(!is.na(change)) %>%
  group_by(variable) %>%
  summarise(p_perm_anova = perm_p(change, cluster), .groups = "drop")
perm_tab


#18. Tables for appendix -----------------------------
cluster_profile                 # per-cluster means of the Garmin changes (step 9)
glu_summary                     # n, mean, sd, median, q1, q3 per cluster and outcome (step 15)
test_results                    # Kruskal-Wallis and ANOVA results (step 18)
perm_tab                        # you already sent this
sil_k                           # silhouette values for k = 2, 3, 4¨

clust_cc %>%
  group_by(cluster) %>%
  summarise(n = n(),
            across(all_of(change_vars), list(mean = mean, sd = sd), .names = "{.col}_{.fn}"))
