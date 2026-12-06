%% plot_parameters.m
% Parameters and CVs of all fitted meals: per participant, and per phase (EF/PO/ML).
% Run from the Model_identification folder (contains results/).
clear; clc; close all

%% SETTINGS
res_dir = fullfile(pwd, 'results');
out_dir = fullfile(pwd, 'figures');
cv_thr  = 100;                    % [%] CV above this = not identifiable
box_only_identifiable = true;     % boxplots use only meals with CV <= cv_thr

params = {'S_I','k_abs','k_max','k_min','b','d','p_2','G_b','GEZI','k_a2','k_e','tau_g'};
log_params = {'S_I','k_abs','k_max','k_min','p_2','GEZI'};   % shown on a log y-axis

phase_names = {'EF','PO','ML'};
phase_col   = [0.85 0.33 0.10;  0.00 0.45 0.74;  0.47 0.67 0.19];   % EF, PO, ML

if ~isfolder(out_dir), mkdir(out_dir); end

%% LOAD ALL FITS
files = dir(fullfile(res_dir, 'res_b_*.mat'));
n  = numel(files);
np = numel(params);
if n == 0, error('No res_b_*.mat files in %s', res_dir); end

val = NaN(n, np);  cv = NaN(n, np);
ID  = NaN(n, 1);   meal_num = NaN(n, 1);

for f = 1:n
    tok = regexp(files(f).name, '^res_b_(\d+)_(\d+)\.mat$', 'tokens', 'once');
    if isempty(tok), warning('Unexpected file name: %s', files(f).name); continue; end
    ID(f)       = str2double(tok{1});
    meal_num(f) = str2double(tok{2});

    S = load(fullfile(files(f).folder, files(f).name), 'Table');
    names = S.Table.Properties.RowNames;
    v = S.Table{:, 1};            % Value
    c = S.Table{:, 2};            % CV %
    for j = 1:np
        k = find(strcmp(names, params{j}), 1);
        if ~isempty(k), val(f,j) = v(k); cv(f,j) = c(k); end
    end
end
cv(cv < 0) = NaN;                 % -1 = fixed, -2 = padding

participant = floor(ID/100);
cycle       = floor(mod(ID,100)/10);
phase_num   = mod(ID,10);
ident       = cv <= cv_thr;       % false for NaN too

% A meal is kept only if ALL criterion parameters are identifiable
crit_params = params;     % or a subset, e.g. {'S_I','k_abs','k_max','k_min','b','d','G_b'}
crit_idx    = find(ismember(params, crit_params));

meal_ok = all(~isnan(val(:,crit_idx)), 2) & ...
          all(cv(:,crit_idx) <= cv_thr | isnan(cv(:,crit_idx)), 2);
% NaN CV (fixed parameter or missing) does not exclude the meal; a missing VALUE does.

fprintf('%d of %d meals kept (all criterion parameters CV <= %d%%)\n', ...
    sum(meal_ok), n, cv_thr);
fprintf('Kept per phase: EF %d, PO %d, ML %d\n', ...
    sum(meal_ok & phase_num==1), sum(meal_ok & phase_num==2), sum(meal_ok & phase_num==3));

% which parameter excludes most meals
bad_by_param = sum(cv(:,crit_idx) > cv_thr, 1);
disp(table(params(crit_idx)', bad_by_param', 'VariableNames', {'parameter','n_meals_CV_above_thr'}))

%% TABLES
T = table(files_names(files), participant, cycle, phase_num, 'VariableNames', ...
    {'file','participant','cycle','phase'});
T.phase = categorical(phase_num, 1:3, phase_names);
for j = 1:np
    T.(params{j})          = val(:,j);
    T.([params{j} '_CV'])  = cv(:,j);
end
writetable(T, fullfile(out_dir, 'parameters_all_meals.csv'));

n_est   = sum(~isnan(cv), 1)';
n_bad   = sum(cv > cv_thr, 1)';
summary = table(params', n_est, n_bad, round(100*n_bad./max(n_est,1),1), ...
    'VariableNames', {'parameter','n_estimated','n_CV_above_thr','pct_not_identifiable'});
disp(summary)
writetable(summary, fullfile(out_dir, 'parameter_identifiability.csv'));

%% FIGURE 1: one point per meal, per participant
parts = unique(participant(~isnan(participant)));
xpos  = arrayfun(@(p) find(parts == p), participant);
rng(1); jit = (rand(n,1) - 0.5) * 0.5;

fig1 = figure('Color','w','Position',[50 50 1500 850]);
tl = tiledlayout(3, 4, 'TileSpacing','compact','Padding','compact');
for j = 1:np
    nexttile; hold on
    T.meal_ok = meal_ok;
    for p = 1:3
        m  = phase_num == p & ~isnan(val(:,j));
        mi = m & ident(:,j);          % identifiable: filled
        mb = m & ~ident(:,j);         % CV above threshold: hollow
        scatter(xpos(mi)+jit(mi), val(mi,j), 36, phase_col(p,:), 'filled');
        scatter(xpos(mb)+jit(mb), val(mb,j), 36, phase_col(p,:), 'LineWidth', 1);
    end
    if ismember(params{j}, log_params), set(gca,'YScale','log'); end
    set(gca, 'XTick', 1:numel(parts), 'XTickLabel', parts, 'XLim', [0.4 numel(parts)+0.6]);
    title(strrep(params{j}, '_', '\_')); grid on; box on
end
xlabel(tl, 'Participant'); ylabel(tl, 'Parameter value');
title(tl, sprintf('Parameters per meal (filled: CV \\leq %d%%, hollow: CV > %d%%)', cv_thr, cv_thr));
% legend with phase colours
nexttile(1); hold on
h = gobjects(3,1);
for p = 1:3, h(p) = scatter(NaN, NaN, 36, phase_col(p,:), 'filled'); end
legend(h, phase_names, 'Location', 'best');
saveas(fig1, fullfile(out_dir, 'parameters_per_participant.png'));
savefig(fig1, fullfile(out_dir, 'parameters_per_participant.fig'));

%% FIGURE 2: boxplots EF / PO / ML per parameter
fig2 = figure('Color','w','Position',[50 50 1500 850]);
tl2 = tiledlayout(3, 4, 'TileSpacing','compact','Padding','compact');
for j = 1:np
    nexttile; hold on
    T.meal_ok = meal_ok;
    ok = ~isnan(val(:,j)) & ismember(phase_num, 1:3);
    if box_only_identifiable, ok = ok & meal_ok; end
    if any(ok)
        boxchart(phase_num(ok), val(ok,j), 'BoxFaceColor', [0.6 0.6 0.6], 'MarkerStyle', 'none');
        for p = 1:3
            m = ok & phase_num == p;
            scatter(p + (rand(sum(m),1)-0.5)*0.3, val(m,j), 22, phase_col(p,:), 'filled');
        end
    end
    if ismember(params{j}, log_params), set(gca,'YScale','log'); end
    set(gca, 'XTick', 1:3, 'XTickLabel', phase_names, 'XLim', [0.4 3.6]);
    title(sprintf('%s (n = %d/%d/%d)', strrep(params{j},'_','\_'), ...
        sum(ok & phase_num==1), sum(ok & phase_num==2), sum(ok & phase_num==3)));
    grid on; box on
end
ylabel(tl2, 'Parameter value');
ttl = 'Parameters by menstrual phase';
if box_only_identifiable, ttl = sprintf('%s (only CV \\leq %d%%)', ttl, cv_thr); end
title(tl2, ttl);
saveas(fig2, fullfile(out_dir, 'parameters_boxplot_phase.png'));
savefig(fig2, fullfile(out_dir, 'parameters_boxplot_phase.fig'));

%% FIGURE 3: CV per parameter (identifiability overview)
fig3 = figure('Color','w','Position',[50 50 900 500]); hold on
for j = 1:np
    m = ~isnan(cv(:,j));
    scatter(j + (rand(sum(m),1)-0.5)*0.4, cv(m,j), 20, 'k', 'filled', 'MarkerFaceAlpha', 0.5);
end
yline(cv_thr, 'r--', sprintf('%d%%', cv_thr));
set(gca, 'XTick', 1:np, 'XTickLabel', strrep(params,'_','\_'), 'YScale', 'log');
ylabel('CV [%]'); title('CV of each parameter, one point per meal'); grid on; box on
saveas(fig3, fullfile(out_dir, 'parameters_CV.png'));

fprintf('Done: %d fitted meals, %d participants. Figures and CSVs in %s\n', n, numel(parts), out_dir);

%% helper
function c = files_names(files), c = string({files.name}'); end


%% LIST OF NON-IDENTIFIABLE FITS (res_ files)
bad_idx = find(~meal_ok);
fprintf('\n%d of %d fits non-identifiable (CV >= %d%% in at least one parameter):\n\n', ...
    numel(bad_idx), n, cv_thr);

for q = 1:numel(bad_idx)
    i  = bad_idx(q);
    pj = crit_idx(cv(i, crit_idx) >= cv_thr | isnan(val(i, crit_idx)));
    fprintf('%-28s  P%02d  c%d  %s   ->  %s\n', ...
        files(i).name, participant(i), cycle(i), phase_names{phase_num(i)}, ...
        strjoin(params(pj), ', '));
end


%% PARTICIPANTS WITH VALUES IN ALL 3 PHASES
parts_c = unique(participant(~isnan(participant)));
cnt_all = zeros(numel(parts_c), 3);     % fitted meals per participant and phase
cnt_ok  = zeros(numel(parts_c), 3);     % identifiable meals (meal_ok) per participant and phase
for a = 1:numel(parts_c)
    for p = 1:3
        in_cell = participant == parts_c(a) & phase_num == p;
        cnt_all(a,p) = sum(in_cell);
        cnt_ok(a,p)  = sum(in_cell & meal_ok);
    end
end

complete_all = all(cnt_all >= 1, 2);
complete_ok  = all(cnt_ok  >= 1, 2);

Tcnt = table(parts_c, cnt_ok(:,1), cnt_ok(:,2), cnt_ok(:,3), complete_ok, ...
    'VariableNames', {'participant', phase_names{1}, phase_names{2}, phase_names{3}, 'all3_phases'});
disp(Tcnt)

fprintf('Participants with at least 1 fitted meal in all 3 phases:       %d of %d\n', ...
    sum(complete_all), numel(parts_c));
fprintf('Participants with at least 1 IDENTIFIABLE meal in all 3 phases: %d of %d\n', ...
    sum(complete_ok), numel(parts_c));
fprintf('IDs (identifiable, all 3 phases): %s\n', mat2str(parts_c(complete_ok)'));


%% FIGURE 4: participants with identifiable meals in all 3 phases, lines across phases
sel   = parts_c(complete_ok);          % [1 2 5 10 63]
nsel  = numel(sel);
cols  = lines(nsel);

fig4 = figure('Color','w','Position',[50 50 1500 850]);
tl4  = tiledlayout(3, 4, 'TileSpacing','compact','Padding','compact');
rng(2);

for j = 1:np
    nexttile; hold on
    is_log = ismember(params{j}, log_params);

    for a = 1:nsel
        y = NaN(1,3);                                   % one summary value per phase
        for p = 1:3
            m = participant == sel(a) & phase_num == p & meal_ok & ~isnan(val(:,j));
            if ~any(m), continue; end
            if is_log
                y(p) = exp(mean(log(val(m,j))));        % geometric mean for log-scaled parameters
            else
                y(p) = mean(val(m,j));
            end
            % individual meals as faint dots (useful if >1 meal in a phase)
            scatter(p + (rand(sum(m),1)-0.5)*0.08, val(m,j), 18, cols(a,:), ...
                'filled', 'MarkerFaceAlpha', 0.35, 'HandleVisibility', 'off');
        end
        k = ~isnan(y);
        plot(find(k), y(k), '-o', 'Color', cols(a,:), 'LineWidth', 1.5, ...
            'MarkerFaceColor', cols(a,:), 'MarkerSize', 6, ...
            'DisplayName', sprintf('P%d', sel(a)));
    end

    if is_log, set(gca, 'YScale', 'log'); end
    set(gca, 'XTick', 1:3, 'XTickLabel', phase_names, 'XLim', [0.6 3.4]);
    title(strrep(params{j}, '_', '\_')); grid on; box on
end

nexttile(1); legend('Location', 'best');
ylabel(tl4, 'Parameter value');
title(tl4, sprintf('Within-participant change across phases (n = %d participants, CV \\leq %d%%)', nsel, cv_thr));

saveas(fig4, fullfile(out_dir, 'parameters_paired_phase.png'));
savefig(fig4, fullfile(out_dir, 'parameters_paired_phase.fig'));


