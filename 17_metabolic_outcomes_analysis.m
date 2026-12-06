%% plot_phase_profiles.m
% Mean ± SEM of model glucose G(t) and meal rate of appearance Ra(t),
% one trace per menstrual cycle phase (EF, PO, ML).
% Run from the folder that contains 'results' (or change res_dir).
% Save as its own file (not inside plot_parameters.m).

clear; clc; close all

%% ---- settings --------------------------------------------------------
res_dir  = fullfile(pwd,'results');       % or fullfile(pwd,'results_2611')
out_dir  = fullfile(pwd,'figures');
if ~isfolder(out_dir), mkdir(out_dir); end

glucose_var       = 4;      % 4 = plasma G (Y(:,4)),  6 = interstitial G (Y(:,6))
delta_G           = false;  % true: plot G(t) - G(0) to remove baseline differences
only_identifiable = true;   % all 12 core parameters with CV < 100 %
exclude_snack     = false;  % true: drop meals that contain a snack
dt                = 1;      % grid step [min]

phase_names = {'EF','PO','ML'};
cols = [0.00 0.45 0.74;  0.85 0.33 0.10;  0.47 0.67 0.19];

%% ---- load results ----------------------------------------------------
files = dir(fullfile(res_dir,'res_b_*.mat'));
fprintf('Folder: %s\nFiles found: %d\n',res_dir,numel(files));
if isempty(files), error('No res_b_*.mat in %s',res_dir); end

M = struct('phase',{},'T',{},'G',{},'Ra',{},'tspan',{});
skip = struct('name',0,'phase',0,'cv',0,'snack',0,'err',0);

for k = 1:numel(files)
    tok = regexp(files(k).name,'^res_b_(\d+)_(\d+)\.mat$','tokens','once');
    if isempty(tok), skip.name = skip.name+1; continue, end
    ph = mod(str2double(tok{1}),10);            % last digit of ID: 1=EF 2=PO 3=ML
    if ~ismember(ph,1:3), skip.phase = skip.phase+1; continue, end

    try
        S = load(fullfile(res_dir,files(k).name),'T','Y','data','CV');
        d = S.data;

        if only_identifiable
            if d.flag_snack, idx = [1:11 14]; else, idx = 1:12; end
            cv = S.CV(idx);                     % S_I,k_abs,k_max,k_min,b,d,p_2,G_b,GEZI,k_a2,k_e,tau_g
            if any(isnan(cv)) || any(cv >= 100), skip.cv = skip.cv+1; continue, end
        end
        if exclude_snack && d.flag_snack, skip.snack = skip.snack+1; continue, end

        [Tu,iu] = unique(S.T(:));
        Ra = d.Ra(:);                           % [mg/kg/min], study meal only

        M(end+1).phase = ph;                    %#ok<SAGROW>
        M(end).T     = Tu;
        M(end).G     = S.Y(iu,glucose_var);
        M(end).Ra    = Ra(iu);
        M(end).tspan = d.t_span(:)';
    catch ME
        skip.err = skip.err+1;
        fprintf('  %s: %s\n',files(k).name,ME.message);
    end
end

fprintf('Kept %d | skipped: name %d, phase %d, CV %d, snack %d, error %d\n', ...
    numel(M),skip.name,skip.phase,skip.cv,skip.snack,skip.err);
if isempty(M), error('No meals kept - see skip counts above.'); end

%% ---- common time grid (inside the fit window of all meals) -----------
tg = ceil(max(arrayfun(@(m) m.tspan(1),   M))) : dt : ...
     floor(min(arrayfun(@(m) m.tspan(end), M)));

G = nan(numel(M),numel(tg));
R = G;
for i = 1:numel(M)
    G(i,:) = interp1(M(i).T,M(i).G, tg,'linear',NaN);
    R(i,:) = interp1(M(i).T,M(i).Ra,tg,'linear',NaN);
    if delta_G
        G(i,:) = G(i,:) - interp1(M(i).T,M(i).G,0,'linear');
    end
end
ph_all = [M.phase];

%% ---- plot ------------------------------------------------------------
fig = figure('Color','w','Position',[100 100 700 650]);
ax(1) = subplot(2,1,1); hold on
ax(2) = subplot(2,1,2); hold on

for p = 1:3
    idx = ph_all == p;
    n   = sum(idx);
    fprintf('%s: n = %d meals\n',phase_names{p},n);
    if n == 0, continue, end
    for a = 1:2
        if a == 1, X = G(idx,:); else, X = R(idx,:); end
        mu  = mean(X,1,'omitnan');
        sem = std(X,0,1,'omitnan') ./ sqrt(sum(~isnan(X),1));
        axes(ax(a));                                                    %#ok<LAXES>
        fill([tg fliplr(tg)],[mu+sem fliplr(mu-sem)],cols(p,:), ...
             'FaceAlpha',0.18,'EdgeColor','none','HandleVisibility','off');
        plot(tg,mu,'-','Color',cols(p,:),'LineWidth',2, ...
             'DisplayName',sprintf('%s (n = %d)',phase_names{p},n));
    end
end

axes(ax(1));
if delta_G, ylabel('\DeltaG(t) [mg/dL]'); else, ylabel('G(t) [mg/dL]'); end
legend('Location','best','Box','off'); box off
title('Mean \pm SEM by menstrual cycle phase')

axes(ax(2));
ylabel('R_a(t) [mg/kg/min]'); xlabel('Time from meal [min]'); box off

linkaxes(ax,'x'); xlim(ax(1),[tg(1) tg(end)])

exportgraphics(fig,fullfile(out_dir,'phase_profiles_G_Ra.png'),'Resolution',300);
exportgraphics(fig,fullfile(out_dir,'phase_profiles_G_Ra.pdf'),'ContentType','vector');




%% metabolic_outcomes_by_phase.m
% MI-OMM metabolic outcomes (Appendix A of the reference paper):
%   NRa(t) = Ra(t)*BW/D          [1/min]   (A10)
%   GR(t)  = 100*Qsto(t)/D       [%]       (A11),  Qsto = Qsto1+Qsto2 = Y(:,1)+Y(:,2)
%   TGR50% = time at which GR = 50 %      [min]
%   AURa2h / AURa3h = integral of NRa over 0-120 / 0-180 min   [-]
%   S_I    = insulin sensitivity (model parameter)
% Phase effect tested with a linear mixed model: outcome ~ phase + (1|participant).
% Run from the folder that contains 'results' (own file, not inside another script).

clear; clc; close all

%% ---- settings --------------------------------------------------------
res_dir  = fullfile(pwd,'results');       % or fullfile(pwd,'results_2611')
out_dir  = fullfile(pwd,'figures');
if ~isfolder(out_dir), mkdir(out_dir); end

only_identifiable = true;   % all 12 core parameters with CV < 100 %
exclude_snack     = false;
dt                = 1;      % grid step [min]
log_vars          = {'S_I'};% outcomes analysed on the log scale (effects as ratios)

phase_names = {'EF','PO','ML'};
cols = [0.00 0.45 0.74;  0.85 0.33 0.10;  0.47 0.67 0.19];

%% ---- load results ----------------------------------------------------
files = dir(fullfile(res_dir,'res_b_*.mat'));
fprintf('Folder: %s\nFiles found: %d\n',res_dir,numel(files));
if isempty(files), error('No res_b_*.mat in %s',res_dir); end

tg = (0:dt:299)';                           % time grid after the meal (t = 0 = meal)
NRa = []; GR = [];
info = table('Size',[0 9],'VariableTypes', ...
    {'string','double','double','double','double','double','double','double','double'}, ...
    'VariableNames',{'file','participant','cycle','phase','S_I','TGR50','AURa2h','AURa3h','has_snack'});
skip = struct('name',0,'phase',0,'cv',0,'snack',0,'err',0);

for k = 1:numel(files)
    tok = regexp(files(k).name,'^res_b_(\d+)_(\d+)\.mat$','tokens','once');
    if isempty(tok), skip.name = skip.name+1; continue, end
    id = str2double(tok{1});
    ph = mod(id,10);                        % 1=EF 2=PO 3=ML
    if ~ismember(ph,1:3), skip.phase = skip.phase+1; continue, end

    try
        S = load(fullfile(res_dir,files(k).name),'T','Y','data','CV');
        d = S.data;

        if only_identifiable
            if d.flag_snack, idx = [1:11 14]; else, idx = 1:12; end
            cv = S.CV(idx);
            if any(isnan(cv)) || any(cv >= 100), skip.cv = skip.cv+1; continue, end
        end
        if exclude_snack && d.flag_snack, skip.snack = skip.snack+1; continue, end

        [Tu,iu] = unique(S.T(:));
        D   = d.carb;                                   % [mg] study meal
        BW  = d.BW;                                     % [kg]
        nra = d.Ra(:)*BW/D;   nra = nra(iu);            % [1/min]
        gr  = 100*(S.Y(iu,1)+S.Y(iu,2))/D;              % [%]

        nra_g = interp1(Tu,nra,tg,'linear',NaN);
        gr_g  = interp1(Tu,gr, tg,'linear',NaN);

        j = find(gr_g <= 50,1,'first');                 % TGR50%
        if isempty(j),   tgr50 = NaN;
        elseif j == 1,   tgr50 = tg(1);
        else,            tgr50 = interp1(gr_g([j-1 j]),tg([j-1 j]),50);
        end

        m2 = tg <= 120;  m3 = tg <= 180;                % AURa
        aur2 = trapz(tg(m2),nra_g(m2));
        aur3 = trapz(tg(m3),nra_g(m3));

        NRa(end+1,:) = nra_g';                          %#ok<SAGROW>
        GR(end+1,:)  = gr_g';                           %#ok<SAGROW>
        info(end+1,:) = {string(files(k).name), floor(id/100), mod(floor(id/10),10), ph, ...
                         d.S_I, tgr50, aur2, aur3, double(d.flag_snack)};   %#ok<SAGROW>
    catch ME
        skip.err = skip.err+1;
        fprintf('  %s: %s\n',files(k).name,ME.message);
    end
end

fprintf('Kept %d meals from %d participants | skipped: name %d, phase %d, CV %d, snack %d, error %d\n', ...
    height(info),numel(unique(info.participant)), ...
    skip.name,skip.phase,skip.cv,skip.snack,skip.err);
if isempty(info), error('No meals kept - see skip counts above.'); end

writetable(info,fullfile(out_dir,'metabolic_outcomes_per_meal.csv'));

%% ---- descriptive summary + linear mixed model ------------------------
vars = {'S_I','TGR50','AURa2h','AURa3h'};
tbl  = info;
tbl.phase_c = categorical(info.phase,1:3,phase_names);   % reference level = EF
tbl.pid     = categorical(info.participant);

fprintf('\n=== Median [IQR] by phase ===\n');
for v = 1:numel(vars)
    for p = 1:3
        x = info.(vars{v})(info.phase==p);
        fprintf('%-7s %-3s n=%3d  %.4g [%.4g - %.4g]\n',vars{v},phase_names{p}, ...
            sum(~isnan(x)),median(x,'omitnan'),prctile(x,25),prctile(x,75));
    end
end

fprintf('\n=== Linear mixed model: outcome ~ phase + (1|participant) ===\n');
contrasts = {'PO vs EF',[0 1 0]; 'ML vs EF',[0 0 1]; 'ML vs PO',[0 -1 1]};
LMM = table();
for v = 1:numel(vars)
    y = tbl.(vars{v});
    uselog = ismember(vars{v},log_vars);
    if uselog, y = log(y); end
    t = tbl;  t.y = y;
    t = t(~isnan(t.y) & isfinite(t.y),:);
    t.phase_c = removecats(t.phase_c);
    try
        lme = fitlme(t,'y ~ phase_c + (1|pid)');
        an  = anova(lme);                                % omnibus F-test of phase
        p_omni = an.pValue(strcmp(an.Term,'phase_c'));
        fprintf('\n%s (n = %d meals, %d participants)%s\n  Omnibus phase effect: F(%d,%d) = %.2f, p = %.3g\n', ...
            vars{v},height(t),numel(unique(t.pid)),ternary(uselog,' [log scale]',''), ...
            an.DF1(strcmp(an.Term,'phase_c')),an.DF2(strcmp(an.Term,'phase_c')), ...
            an.FStat(strcmp(an.Term,'phase_c')),p_omni);

        beta = fixedEffects(lme);
        pr = nan(3,1); est = nan(3,1);
        for c = 1:3
            H = contrasts{c,2};
            pr(c)  = coefTest(lme,H);
            est(c) = H*beta;
        end
        [~,ord] = sort(pr); padj = nan(3,1); run = 0;     % Holm adjustment
        for i = 1:3
            run = max(run,(3-i+1)*pr(ord(i))); padj(ord(i)) = min(1,run);
        end
        for c = 1:3
            if uselog
                fprintf('  %s: ratio = %.3f, p = %.3g, p(Holm) = %.3g\n', ...
                    contrasts{c,1},exp(est(c)),pr(c),padj(c));
            else
                fprintf('  %s: diff = %.4g, p = %.3g, p(Holm) = %.3g\n', ...
                    contrasts{c,1},est(c),pr(c),padj(c));
            end
        end
        LMM = [LMM; table(string(vars{v}),p_omni,pr(1),pr(2),pr(3),padj(1),padj(2),padj(3), ...
            'VariableNames',{'outcome','p_phase','p_PO_EF','p_ML_EF','p_ML_PO', ...
            'pHolm_PO_EF','pHolm_ML_EF','pHolm_ML_PO'})]; %#ok<AGROW>
    catch ME
        fprintf('  %s: model failed (%s)\n',vars{v},ME.message);
    end
end
writetable(LMM,fullfile(out_dir,'lmm_phase_effects.csv'));

%% ---- Figure 1: mean +/- SEM traces per phase -------------------------
f1 = figure('Color','w','Position',[100 100 700 650]);
ax(1) = subplot(2,1,1); hold on
ax(2) = subplot(2,1,2); hold on
for p = 1:3
    idx = info.phase == p;  n = sum(idx);
    for a = 1:2
        if a == 1, X = NRa(idx,:); else, X = GR(idx,:); end
        mu  = mean(X,1,'omitnan');
        sem = std(X,0,1,'omitnan')./sqrt(sum(~isnan(X),1));
        axes(ax(a));                                                    %#ok<LAXES>
        fill([tg' fliplr(tg')],[mu+sem fliplr(mu-sem)],cols(p,:), ...
            'FaceAlpha',0.18,'EdgeColor','none','HandleVisibility','off');
        plot(tg,mu,'-','Color',cols(p,:),'LineWidth',2, ...
            'DisplayName',sprintf('%s (n = %d)',phase_names{p},n));
    end
end
axes(ax(1)); ylabel('NR_a(t) [min^{-1}]'); legend('Location','northeast','Box','off'); box off
title('Mean \pm SEM by menstrual cycle phase')
axes(ax(2)); ylabel('GR(t) [%]'); xlabel('Time from meal [min]'); box off
plot([0 299],[50 50],'k:','HandleVisibility','off')
linkaxes(ax,'x'); xlim(ax(1),[0 300])
drawnow;
exportgraphics(f1,fullfile(out_dir,'NRa_GR_by_phase.png'),'Resolution',300);
try
    exportgraphics(f1,fullfile(out_dir,'NRa_GR_by_phase.pdf'),'ContentType','vector');
catch
    print(f1,fullfile(out_dir,'NRa_GR_by_phase.pdf'),'-dpdf','-bestfit');
end

%% ---- Figure 2: per-meal outcomes by phase ----------------------------
f2 = figure('Color','w','Position',[100 100 1100 320]);
ylab = {'S_I [min^{-1}/(\muU/mL)]','TGR_{50%} [min]','AUR_{a,2h} [-]','AUR_{a,3h} [-]'};
for v = 1:numel(vars)
    subplot(1,numel(vars),v); hold on
    ph_cat = categorical(info.phase,1:3,phase_names);
    boxchart(ph_cat,info.(vars{v}),'BoxFaceColor',[0.5 0.5 0.5],'MarkerStyle','none');
    for p = 1:3
        x = info.(vars{v})(info.phase==p);
        scatter(p+0.12*(rand(size(x))-0.5)*2,x,14,cols(p,:),'filled','MarkerFaceAlpha',0.6);
    end
    ylabel(ylab{v}); box off
    if ~isempty(LMM) && any(LMM.outcome == vars{v})
        title(sprintf('p_{phase} = %.2g',LMM.p_phase(LMM.outcome == vars{v})),'FontWeight','normal');
    end
end
exportgraphics(f2,fullfile(out_dir,'outcomes_by_phase.png'),'Resolution',300);
exportgraphics(f2,fullfile(out_dir,'outcomes_by_phase.pdf'),'ContentType','vector');

function s = ternary(c,a,b), if c, s = a; else, s = b; end, end
