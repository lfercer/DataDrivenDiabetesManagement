%% plot_weighted_residuals.m
% Mean +- SD of weighted residuals across IDENTIFIABLE meal identifications.
% Run from the folder that contains results/ (same as Main_MIOMM_function).
clear; clc; close all

%% SETTINGS
res_dir   = fullfile(pwd, 'results');
out_dir   = fullfile(pwd, 'figures');
h_before  = 2;                  % [h] match data_extraction_fun call
h_after   = 5;                  % [h]
bin_min   = 5;                  % [min] bin width
min_meals = 2;                  % bins with fewer meals than this are hidden

cv_thr      = 100;              % [%] CV >= this = not identifiable
crit_params = {'S_I','k_abs','k_max','k_min','b','d','p_2','G_b','GEZI','k_a2','k_e','tau_g'};
                                % same criterion as in plot_parameters.m

if ~isfolder(out_dir), mkdir(out_dir); end

%% LIST FILES AND KEEP ONLY IDENTIFIABLE MEALS
files_all = dir(fullfile(res_dir, 'res_b*.mat'));
if isempty(files_all), error('No res_b*.mat files found in %s', res_dir); end

keep = false(numel(files_all), 1);
for f = 1:numel(files_all)
    S = load(fullfile(files_all(f).folder, files_all(f).name), 'Table');
    names = S.Table.Properties.RowNames;
    v = S.Table{:, 1};                 % value
    c = S.Table{:, 2};                 % CV %
    c(c < 0) = NaN;                    % -1 = fixed, -2 = padding

    ok = true;
    for j = 1:numel(crit_params)
        k = find(strcmp(names, crit_params{j}), 1);
        if isempty(k) || isnan(v(k)) || (~isnan(c(k)) && c(k) >= cv_thr)
            ok = false; break
        end
    end
    keep(f) = ok;
end
files = files_all(keep);
fprintf('%d of %d fits are identifiable (all criterion parameters CV < %d%%)\n', ...
    numel(files), numel(files_all), cv_thr);
if isempty(files), error('No identifiable meals to plot.'); end

%% LOAD RESIDUALS
edges   = -h_before*60 : bin_min : h_after*60;      % [min]
centers = edges(1:end-1) + diff(edges)/2;
W = NaN(numel(files), numel(centers));              % one row per meal

for f = 1:numel(files)
    S = load(fullfile(files(f).folder, files(f).name), 'data');
    d = S.data;

    nCGM = numel(d.CGM);
    wres = d.obj_fun(1:nCGM);       % weighted CGM residuals (CGM first, then SMBG)
    wres = wres(:);
    t    = d.t_CGM(:);

    bin = discretize(t, edges);
    for b = 1:numel(centers)
        W(f, b) = mean(wres(bin == b), 'omitnan');
    end
end

%% SUMMARY ACROSS MEALS
n_per_bin = sum(~isnan(W), 1);
mu = mean(W, 1, 'omitnan');
sd = std(W, 0, 1, 'omitnan');

ok = n_per_bin >= min_meals;
mu(~ok) = NaN;
sd(~ok) = NaN;

v = ~isnan(mu) & ~isnan(sd);        % only valid bins go into the band
fprintf('%d meals loaded, %d/%d bins plotted (max meals per bin: %d)\n', ...
    numel(files), sum(v), numel(centers), max(n_per_bin));

% pooled RMS of the weighted residuals per bin (all meals together)
rms_bin = NaN(1, numel(centers));
for b = 1:numel(centers)
    vals = [];
    for f = 1:numel(files)
        % collect the residuals of each meal in this bin
        S = load(fullfile(files(f).folder, files(f).name), 'data');
        d = S.data; nCGM = numel(d.CGM);
        wres = d.obj_fun(1:nCGM); wres = wres(:);
        bin = discretize(d.t_CGM(:), edges);
        vals = [vals; wres(bin == b)]; %#ok<AGROW>
    end
    if numel(vals) >= min_meals, rms_bin(b) = sqrt(mean(vals.^2)); end
end
plot(centers, rms_bin, 'k-', 'LineWidth', 1.5); yline(1, 'k:');

%% PLOT
fig = figure('Color', 'w');
hold on

if any(v)
    fill([centers(v) fliplr(centers(v))], [mu(v)+sd(v) fliplr(mu(v)-sd(v))], ...
         [0.6 0.7 1], 'FaceAlpha', 0.3, 'EdgeColor', 'none');
end
plot(centers, mu, 'b-', 'LineWidth', 2);
yline(0, 'k--');
xline(0, 'm--');
yline( 2, 'r:');
yline(-2, 'r:');

grid on
xlabel('Time from meal [min]')
ylabel('Weighted residuals')
title(sprintf('Mean \\pm SD of weighted residuals (n = %d identifiable meals)', numel(files)))
legend({'\pm SD', 'mean'}, 'Location', 'best')
xlim([-h_before*60 h_after*60])

%% SAVE
saveas(fig, fullfile(out_dir, 'weighted_residuals_mean_SD_identifiable.png'));
savefig(fig, fullfile(out_dir, 'weighted_residuals_mean_SD_identifiable.fig'));
fprintf('Saved figures in %s\n', out_dir);
