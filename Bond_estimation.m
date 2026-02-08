% =====
% Bond estimation model
% =====

% Annualized HPR und excess return viel zu hoch?

% Minimum Parameter set/ eligible criteria for investing
    % at t, i equal x, to be sufficient (range +/-10%)

% Duration: Elasticity towards the present value to a change in market
    % interest rates - point in time for reinvestment towards price effect
% Modified duration: absolute change of present value towards one percent
    % change in interest rates - delta PV
% Convexity: degree of curvature between price and interest rate (positive:
    % decreasing interest rate -> increasing returns, increasing interest
    % rate lower losses
% Basis Point value: value/quote of bond and linearity towards return
    % increase or decrease
% Spread Duration: applied risk of state/company bonds towards credit
    % spreads
% additional: Key rate duration

clear;clc;close all;

% === Model estimation of yield curve ===
% NS, NSS, PCHIP
% Nelson Siegel method
% Nelson Siegel Svensson method
% Quasi Cubic Hermite Spline method (FED - datapoint wise)
        curveModel = 'PCHIP';
% cont, annual - interest rate calculation
        compounding = 'annual';

% === Count Methode Interest ===
% 0 - act/act, 1-30/360 SIA, 2-act/360, 
% 3-act/365, 4-30/360PSA, 5-30/360 ISDA, 
% 6-30/360 European
        dayCount = 3;
% === actual date ===
        settleDate = datetime(2026,2,04);

% === Holding period ===
        HP_years = 2.0;            % Holding period in years
        reinvestCoupons = true;     % reinvestment of coupon


% Svensson/NS parameter
params = struct();
params.model = curveModel;
params.compounding = compounding;

% ===== Model Yield curve estimations ======
% Beta/Tau                % Regulare values
params.beta0 =  0.035;          %  0.035     % long run yield
params.beta1 = -0.015;          % -0.010     % slope (short end / long end)
params.beta2 =  0.020;          %  0.015     % curvature 1 (medium term hump)
params.beta3 = -0.010;          % -0.005     % curvature 2 (longer term hump)
params.tau1  =  2.500;          %  1.500     % hump location (years)
params.tau2  =  8.000;          %  3.500     % second hump location

% =========
% Treasury and Bond yields for PCHIP
if strcmpi(curveModel, 'PCHIP')
params.model = 'PCHIP';
params.compounding = 'annual';
% Values for Treasury Bills/Bond Yields with respective maturity 
% yield curve modelling
% Data: https://treasurydirect.gov/auctions/announcements-data-results/
billWeeks = [4 6 8 13 17 26 52];
billYields = [0.0363 0.0364 0.0363 0.0360 0.03595 0.03525 0.03655];
bondYears = [2 3 5 7 10 20 30];
bondYields = [0.0358 0.03609 0.03823 0.04018 0.04173 0.04846 0.04825];

curveObj = build_pchip_curve_from_treasury_quotes(billWeeks,billYields,bondYears,bondYields);
else
    params.model = curveModel;
    curveObj = [];
end

timing.enable = true;
timing.daysForward = 180;           % search buy dates in next 180 days
timing.stepDays = 7;                % weekly estiamtion
timing.shiftBpsPerYear = -50;       % rate decision 50 bps per year

% Bond values
bonds = table();
bonds.name = ["Bond A","Bond B","Bond C","Bond D"]';
bonds.tradeDate = repmat(settleDate,4,1);
bonds.maturityDate = [datetime(2032,7,16);
                      datetime(2042,7,18);
                      datetime(2071,6,22);
                      datetime(2071,10,22)];
bonds.settleLagDays = [2;2;2;2];
bonds.couponRate = [0.01625;0.00875;0.0065;0.01625];
bonds.freq = [1;1;1;1];
bonds.face = [100;100;100;100];
bonds.askClean  = [84.950;68.678;29.917;39.773];
bonds.tcBps = [15;15;15;15]; % bps

% transactionCost = struct('type','bps','value',15);  % 15 bps of price

% Model

switch upper(params.model)
    case {'NS','NSS'}
        curveObj = [];

    case 'PCHIP'
        if isempty(curveObj)
            error("PCHIP selected but curveObj not built.");
        end
    otherwise
      % curveObj = build_pchip_curve_from_bonds(bonds,dayCount);
        error("Unknown curveModel '%s'. Use 'NS', 'NSS' or 'PCHIP'.",curveModel);
end

% Result

results = run_many_bonds(bonds,params,curveObj,dayCount,HP_years,reinvestCoupons);
disp("  ");
disp("=== Results ===");
disp(results);

bondSummary = compute_bond_summary(results,params,curveObj,dayCount);
plot_bond_summary_table(bondSummary,curveModel);

if timing.enable
    timingRes = best_time_to_buy_curve(bonds,params,curveObj,dayCount,HP_years,timing);
    plot_best_time_to_buy(timingRes);
end

plot_bond_HPR(results,HP_years);

plot_results_table(results,curveModel);

% fprintf("\n -- Bond Curve Mispricing Check -- \n");
% fprintf("Settlement: %s\n",datestr(settleDate));
% fprintf("Maturity: %s\n", datestr(maturityDate));
% fprintf("Coupon: %.2f%% (%dx)\n", 100*couponRate,freq);
% fprintf("Compounding: %s\n", params.compounding);

% fprintf("\nMarket Ask:      %.4f\n", res.P_ask);
% fprintf("Buy Price:    %.4f (TC=%.4f)\n", res.P_allin_buy,res.transactionCost_buy);
% fprintf("Model Fair Price:   %.4f\n", res.P_model);

% fprintf("\nMispricing:  %.4f (%.3f%%)\n", res.mispricing,res.mispricingPct);
% fprintf("Signal:     %s\n",res.signal);
% fprintf("Fair Sell Target:  %.4f\n",res.sell_target_fair);

% Plot
tgrid = linspace(0.05,15,200);
ygrid = curve_yield(tgrid,params,curveObj);

figure;
plot(tgrid,100*ygrid,'LineWidth',2);
grid on;
xlabel('Maturity (years)');
ylabel('Spot/YTM curve (%)');
title(sprintf('Yield Curve (%s)',params.model));

%% function section

function results = run_many_bonds(bonds,params,curveObj,dayCount,HP_years,reinvestCoupons)
n = height(bonds);
P_model_dirty = nan(n,1);
P_buy_dirty = nan(n,1);
mispr = nan(n,1);
misprPct = nan(n,1);
signal = strings(n,1);
sellFair = nan(n,1);
ytmAsk = nan(n,1);
tMat = nan(n,1);
curveSpot = nan(n,1);

% Clean/Dirty
AI = nan(n,1);              % Accrued Interest
askDirty = nan(n,1);

% Analytics
HPR_curve_annual = nan(n,1);
HPR_curve_total  = nan(n,1);
market_return_HP = nan(n,1);
excess_return_HP = nan(n,1);
P_horizon_curve  = nan(n,1);

settleDateVec = NaT(n,1);

for i = 1:n
    tradeDate = bonds.tradeDate(i);
    lagDays = bonds.settleLagDays(i);
    settleDate = tradeDate + caldays(lagDays);
    settleDateVec(i) = settleDate;

    % Accrued Interest
    AI(i) = accrued_interest(settleDate,bonds.maturityDate(i),bonds.couponRate(i), ...
    bonds.freq(i),bonds.face(i),dayCount);
    askDirty(i) = bonds.askClean(i) + AI(i);

    ytmAsk(i) = bond_ytm_from_dirtyprice( ...
        settleDate, ...
        bonds.maturityDate(i), ...
        bonds.couponRate(i), ...
        bonds.freq(i), ...
        bonds.face(i), ...
        askDirty(i), ...
        dayCount);

    out = price_bond_curve( ...
        settleDate, ...
        bonds.maturityDate(i), ...
        bonds.couponRate(i), ...
        bonds.freq(i), ...
        bonds.face(i), ...
        params, curveObj,dayCount);

    P_model_dirty(i) = out.P_model;

    % Curve Spot at maturity
    tMat(i) = yearfrac(settleDate,bonds.maturityDate(i),dayCount);
    curveSpot(i) = curve_yield(tMat(i),params,curveObj);

    % Transaction costs
    if ismember('tcAbs',bonds.Properties.VariableNames) && ~isnan(bonds.tcAbs(i))
        tc = bonds.tcAbs(i);
    elseif ismember('tcBps',bonds.Properties.VariableNames) && ~isnan(bonds.tcBps(i))
        tc = struct('type','bps','value',bonds.tcBps(i));
    else
        tc = 0;
    end
    % Arbitrage check
    res = bond_arbitrage_check(askDirty(i),tc,out.P_model);
    P_buy_dirty(i) = res.P_buy;
    mispr(i) = res.mispricing;
    misprPct(i) = res.mispricingPct;
    signal(i) = res.signal;
    sellFair(i) = res.sell_target_fair;

    % Holding period statics
    hp = bond_holding_period_return_curve( ...
        settleDate, ...
        bonds.maturityDate(i), ...
        bonds.couponRate(i), ...
        bonds.freq(i), ...
        bonds.face(i), ...
        res.P_buy, ...
        HP_years, ...
        params, curveObj, dayCount, reinvestCoupons);

    HPR_curve_total(i)  = hp.HPR_total;
    HPR_curve_annual(i) = hp.HPR_annual;
    market_return_HP(i) = hp.market_return_HP;
    excess_return_HP(i) = hp.excess_return_HP;
    P_horizon_curve(i)  = hp.P_horizon_curve;
end

results = bonds;
results.settleDate = settleDateVec;
results.accruedInterest = AI;
results.askClean = bonds.askClean;
results.askDirty = askDirty;
results.YTM_ask = ytmAsk;
results.t_maturity = tMat;
results.curve_y_T = curveSpot;

results.P_model_dirty = P_model_dirty;
results.P_buy_dirty = P_buy_dirty;
results.mispricing =  mispr;
results.mispricingPct = misprPct;
results.signal = signal;
results.sell_target_fair = sellFair;

% Holding Period
results.HPR_total_curve = HPR_curve_total;
results.HPR_annual_curve = HPR_curve_annual;
results.market_return_HP = market_return_HP;
results.excess_return_HP = excess_return_HP;
results.P_horizon_curve  = P_horizon_curve;
end

function ytm = bond_ytm_from_dirtyprice(settleDate,maturityDate,couponRate,freq,face,dirtyPrice,dayCount)

[~,cfAmounts, t] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);

obj = @(y) sum(cfAmounts .* (1+y).^(-t)) - dirtyPrice;
y0 = max(0.0001,couponRate);
lb = -0.90;
ub = 0.50;

f_lb = obj(lb);
f_ub = obj(ub);

k = 0;
while sign(f_lb) == sign(f_ub) && k < 50
    ub = ub + 0.50;
    f_ub = obj(ub);
    k = k + 1;
end

k = 0;
while sign(f_lb) == sign(f_ub) && k <50
    lb = lb - 0.05;
    lb = max(lb,-0.99);
    f_lb = obj(lb);
    k = k + 1;
end

if sign(f_lb) == sign(f_ub)
    error("YTM root not bracketed. Try checking price/cashflows. obj(lb) = %.6f, obj(ub) = %.6f",f_lb,f_ub);
end

ytm = fzero(obj,[lb ub]);
ytm = double(ytm);
end

function AI = accrued_interest(settleDate,maturityDate,couponRate,freq,face,dayCount)
monthsStep = 12/freq;
d = maturityDate;
prev = maturityDate;
next = maturityDate;

while d > settleDate
    next = d;
    prev = d - calmonths(monthsStep);
    d = prev;
end

if settleDate < prev
    prev = settleDate;
end

frac_period = yearfrac(prev,next,dayCount);
frac_accrued = yearfrac(prev,settleDate,dayCount);
coupon = (couponRate/freq)*face;
AI = coupon*(frac_accrued/frac_period);
AI = double(AI);
end

function out = price_bond_curve(settleDate,maturityDate,couponRate, freq, face, params, curveObj, dayCount)
[cfDates,cfAmounts,t] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);
y = curve_yield(t,params,curveObj);
df = curve_df_from_yield(t,y,params.compounding);

P_model = sum(cfAmounts.*df);

out.P_model = P_model;
out.cfDates = cfDates;
out.cfAmounts = cfAmounts;
out.t = t;
out.y = y;
out.df = df;
end

function y = curve_yield(t,params,curveObj)
t = max(t,1e-8);
model = upper(params.model);
switch model
    case 'NS'
        beta0 = params.beta0;
        beta1 = params.beta1;
        beta2 = params.beta2;
        tau1  = params.tau1;

    x1 = t./tau1;
    term1 = (1-exp(-x1))./x1;
    term2 = term1 - exp(-x1);

    y = beta0+beta1.*term1 + beta2.*term2;

    case 'NSS'
        beta0 = params.beta0;
        beta1 = params.beta1;
        beta2 = params.beta2;
        beta3 = params.beta3;
        tau1  = params.tau1;
        tau2  = params.tau2;

        x1 = t./tau1;
        x2 = t./tau2;
        term1 = (1-exp(-x1))./x1;
        term2 = term1 - exp(-x1);
        term3 = (1-exp(-x2))./x2-exp(-x2);
        y = beta0+beta1.*term1+beta2.*term2+beta3.*term3;

    case 'PCHIP'
        if isempty(curveObj)
            error("curveObj is empty. Build curveObj for PCHIP first.");
        end
        y = interp1(curveObj.tNodes,curveObj.yNodes,t,'pchip','extrap');

    otherwise
        error("Unknown params.model = '%s'. Use 'NS', 'NSS' or 'PCHIP'.",params.model);
end
end

function df = curve_df_from_yield(t,y,compounding)
switch lower(compounding)
    case 'cont'
        df = exp(-y.*t);
    case 'annual'
        df = 1./(1+y).^t;
    otherwise
        error("Unknown compounding '%s'. Use 'cont' or 'annual'.", compounding);
end
end

function curveObj = build_pchip_curve_from_bonds(bonds,dayCount)
n = height(bonds);
tNodes = nan(n,1);
yNodes = nan(n,1);

for i = 1:n
    tradeDate = bonds.tradeDate(i);
    settleDate = tradeDate + caldays(bonds.settleLagDays(i));
    AI = accrued_interest(settleDate,bonds.maturityDate(i),bonds.couponRate(i), ...
        bonds.freq(i),bonds.face(i),dayCount);
    askDirty = bonds.askClean(i) + AI;
    tNodes(i) = yearfrac(settleDate,bonds.maturityDate(i),dayCount);
    yNodes(i) = bond_ytm_from_dirtyprice( ...
        settleDate, ...
        bonds.maturityDate(i), ...
        bonds.couponRate(i), ...
        bonds.freq(i), ...
        bonds.face(i), ...
        askDirty, ...
        dayCount);
end

% sort Nodes by maturity
[tNodes,idx] = sort(tNodes);
yNodes = yNodes(idx);

[tNodes,uniqIdx] = unique(tNodes,'stable');
yNodes = yNodes(uniqIdx);

curveObj = struct();
curveObj.tNodes = tNodes;
curveObj.yNodes = yNodes;
end

function [cfDate,cfAmounts,yearFracs] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount)

monthsStep = 12/freq;
cfDate = maturityDate;
d = maturityDate;

while d > settleDate
    d = d-calmonths(monthsStep);
    if d > settleDate
        cfDate = [d;cfDate];
    end
end

cfDate = cfDate(cfDate>settleDate);
N = numel(cfDate);
cfAmounts = (couponRate/freq)*face*ones(N,1);
cfAmounts(end) = cfAmounts(end)+face;

yearFracs = zeros(N,1);
for i=1:N
    yearFracs(i) = yearfrac(settleDate,cfDate(i),dayCount);
end
end

function res = bond_arbitrage_check(P_ask,transactionCost,P_model)
if isnumeric(transactionCost)
    tc_buy = transactionCost;
else
    switch lower(transactionCost.type)
        case 'bps'
            tc_buy = (transactionCost.value/10000)*P_ask;
        case 'pct'
            tc_buy = (transactionCost.value/100)*P_ask;
        otherwise
            error("Unknown transactionCost.type");
    end
end

P_buy = P_ask + tc_buy;
mispricing = P_model-P_buy;
mispricingPct = mispricing/P_buy*100;

if mispricing > 0
    signal = "Buy (undervalued vs curve)";
else
    signal = "Hold/No Arb";
end

res.signal = signal;
res.P_model = P_model;
res.P_ask = P_ask;
res.P_buy = P_buy;
res.transactionCost_buy = tc_buy;
res.mispricing = mispricing;
res.mispricingPct = mispricingPct;

res.sell_target_fair = P_model;
end

function plot_results_table(results,curveModel)

T = results(:,{'name','maturityDate','couponRate','freq','askClean','accruedInterest','askDirty','YTM_ask','P_model_dirty','P_buy_dirty','mispricing','mispricingPct','signal'});
T.couponRate = 100*T.couponRate;
T.YTM_ask = 100*T.YTM_ask;

% --- Convert unsupported types for uitable ---
if isstring(T.name);         T.name = cellstr(T.name); end
if isstring(T.signal);       T.signal = cellstr(T.signal); end
if isdatetime(T.maturityDate)
    T.maturityDate = cellstr(datestr(T.maturityDate,'yyyy-mm-dd'));
end

% Ensure everything is char/numeric
C = table2cell(T);

f = figure('Name','Bond Result Summary','Color','w');
t = uitable(f,'Data',C, ...
    'ColumnName',T.Properties.VariableNames, ...
    'Units','normalized','Position',[0.02 0.02 0.96 0.96]);

t.FontSize = 11;
t.ColumnWidth = 'auto';

annotation(f,'textbox',[0.02 0.94 0.96 0.05], ...
    'String',sprintf("Bond Curve Mispricing Summary (%s)",curveModel), ...
    'EdgeColor','none','HorizontalAlignment','center', ...
    'FontSize',14,'FontWeight','bold');

end

function hp = bond_holding_period_return_curve( ...
    settleDate, maturityDate, couponRate, freq, face, P_buy, ...
    HP_years, params, curveObj, dayCount, reinvestCoupons)

horizonDate = settleDate + caldays(round(HP_years*365));
if horizonDate >= maturityDate
   horizonDate = maturityDate;
end

[cfDates,cfAmounts,~] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);

idxBefore = cfDates <= horizonDate;
cfBeforeDates = cfDates(idxBefore);
cfBeforeAmounts = cfAmounts(idxBefore);

tH = yearfrac(settleDate,horizonDate,dayCount);

% Price at horizon
idxAfter = cfDates > horizonDate;
cfAfterDates = cfDates(idxAfter);
cfAfterAmounts = cfAmounts(idxAfter);

if isempty(cfAfterDates)
    P_horizon = 0;
else
    t_from_horizon = zeros(numel(cfAfterDates),1);
    for k = 1:numel(cfAfterDates)
        t_from_horizon(k) = yearfrac(horizonDate,cfAfterDates(k),dayCount);
    end

    y_after = curve_yield(t_from_horizon,params,curveObj);
    df_after = curve_df_from_yield(t_from_horizon,y_after,params.compounding);
    P_horizon = sum(cfAfterAmounts .* df_after);
end

% FV of coupons
FV_coupons = 0;
for k = 1:numel(cfBeforeDates)
    t_k = yearfrac(settleDate,cfBeforeDates(k),dayCount);
    remaining = tH - t_k;

    if reinvestCoupons && remaining > 0
        y_reinv = curve_yield(remaining,params,curveObj);
        if strcmpi(params.compounding,'cont')
            FV_coupons = FV_coupons + cfBeforeAmounts(k)*exp(y_reinv*remaining);
        else
            FV_coupons = FV_coupons + cfBeforeAmounts(k)*(1+y_reinv)^remaining;
        end
    else
        FV_coupons = FV_coupons + cfBeforeAmounts(k);
    end
end

FV_total = P_horizon + FV_coupons;

HPR_total = FV_total/P_buy - 1;

if tH > 0
    HPR_annual = (1+HPR_total)^(1/tH) - 1;
else
    HPR_annual = NaN;
end

% Market benchmark
y_market_HP = curve_yield(tH,params,curveObj);
if strcmpi(params.compounding,'cont')
    market_return_HP = exp(y_market_HP*tH)-1;
else
    market_return_HP = (1+y_market_HP)^tH-1;
end

excess_return_HP = HPR_total - market_return_HP;

hp = struct();
hp.horizonDate = horizonDate;
hp.tH = tH;
hp.P_horizon_curve = P_horizon;
hp.FV_coupons = FV_coupons;
hp.FV_total = FV_total;
hp.HPR_total = HPR_total;
hp.HPR_annual = HPR_annual;
hp.market_return_HP = market_return_HP;
hp.excess_return_HP = excess_return_HP;

end   % <-- IMPORTANT: close the function here

    function plot_bond_HPR(results,HP_years)
        f = figure('Name','Holding Period Return vs Curve','Color','w');
        tiledlayout(2,1,'Padding','compact','TileSpacing','compact');

        nexttile;
        bar(100*results.HPR_annual_curve);
        grid on;
        xticks(1:height(results));
        xticklabels(results.name);
        ylabel('Annualized HPR (%)');
        title(sprintf('Annualized Holding Period Return (HP = %.2f years)',HP_years));

        nexttile;
        bar(100*results.excess_return_HP);
        grid on;
        xticks(1:height(results));
        xticklabels(results.name);
        ylabel('Excess return vs curve (%)');
        title('Excess return vs curve benchmark');
    end

    function timingRes = best_time_to_buy_curve(bonds,params,curveObj,dayCount,HP_years,timing)
        nBonds = height(bonds);
        trade0 = min(bonds.tradeDate);
        datesGrid = (trade0 : caldays(timing.stepDays) : trade0 + caldays(timing.daysForward))';
        nDates = numel(datesGrid);

        HPR = nan(nDates,nBonds);
        for j = 1:nBonds
            for d = 1:nDates
                buyTradeDate = datesGrid(d);
                buySettleDate = buyTradeDate + caldays(bonds.settleLagDays(j));

                if buySettleDate >= bonds.maturityDate(j)
                    continue;
                end

                tYears = yearfrac(trade0,buyTradeDate,dayCount);
                shift = (timing.shiftBpsPerYear/10000)*tYears;

                paramsShift = params;
                paramsShift.beta0 = params.beta0 + shift;
                paramsShift.beta1 = params.beta1 + shift;
                paramsShift.beta2 = params.beta2 + shift;
                if isfield(params,'beta3')
                    paramsShift.beta3 = params.beta3 + shift;
                end

                % buy timing along simulated curve
                outBuy = price_bond_curve( ...
                    buySettleDate, bonds.maturityDate(j),bonds.couponRate(j),bonds.freq(j),bonds.face(j), ...
                    paramsShift, curveObj, dayCount);

                P_buy = outBuy.P_model;

                hp = bond_holding_period_return_curve( ...
                    buySettleDate, bonds.maturityDate(j),bonds.couponRate(j),bonds.freq(j),bonds.face(j), ...
                    P_buy,HP_years,paramsShift,curveObj,dayCount,true);

                HPR(d,j) = hp.HPR_annual;
            end
        end

        bestDate = NaT(nBonds,1);
        bestHPR = nan(nBonds,1);
        for j = 1:nBonds
            [bestHPR(j),idx] = max(HPR(:,j),[],'omitnan');
            bestDate(j) = datesGrid(idx);
        end
        
        timingRes = struct();
        timingRes.datesGrid = datesGrid;
        timingRes.HPR = HPR;
        timingRes.bestDate = bestDate;
        timingRes.bestHPR = bestHPR;
        timingRes.bondNames = bonds.name;
    end

    function plot_best_time_to_buy(timingRes)
        f = figure('Name','Best Time to Buy (Scenario)','Color','w');
        hold on;

        for j = 1:numel(timingRes.bondNames)
            plot(timingRes.datesGrid,100*timingRes.HPR(:,j),'LineWidth',1.5);
        end
        grid on;
        ylabel('Annualized HPR (%)');
        xlabel('Candidate buy date');
        title('Best Time to Buy (Scenario-based)');
        legend(timingRes.bondNames,'Location','best');
    end

    function bondSummary = compute_bond_summary(results,params,curveObj,dayCount)
    n = height(results);
    couponDateNext = NaT(n,1);
    macaulayDur = nan(n,1);
    modDur = nan(n,1);
    effDur = nan(n,1);
    bpv = nan(n,1);
    convexity = nan(n,1);
    spreadDur = nan(n,1);
    spreadBPV = nan(n,1);
    for i = 1:n
        settleDate = results.settleDate(i);
        maturityDate = results.maturityDate(i);
        couponRate = results.couponRate(i);
        freq = results.freq(i);
        face = results.face(i);

        couponDateNext(i) = next_coupon_date(settleDate,maturityDate,freq);

        [cfDates,cfAmounts,t] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);
        y = curve_yield(t,params,curveObj);
        df = curve_df_from_yield(t,y,params.compounding);
        P = sum(cfAmounts.*df);

        % Macaulay Duration
        w = (cfAmounts.*df)/P;
        macaulayDur(i) = sum(w.*t);
        % Modified Duration
        yT = curve_yield(yearfrac(settleDate,maturityDate,dayCount),params,curveObj);

        if strcmpi(params.compounding,'cont')
            modDur(i) = macaulayDur(i);
        else
            modDur(i) = macaulayDur(i)/(1+yT);
        end
        % Effective Duration
        bump = 1e-4;
        P_up = price_with_curve_shift(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,+bump);
        P_down = price_with_curve_shift(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,-bump);

        effDur(i) = (P_down - P_up) / (2*P*bump);
        % BPV
        bpv(i) = (P-P_up);
        % Convexity
        convexity(i) = (P_up + P_down - 2*P)/(P*bump^2);
        % Spread Duration
        [Dspr,BPVspr] = spread_duration_bpv(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount);
        spreadDur(i) = Dspr;
        spreadBPV(i) = BPVspr;
    end

    bondSummary = table();
    bondSummary.Name = results.name;
    bondSummary.SettleDate = results.settleDate;
    bondSummary.Maturity = results.maturityDate;
    bondSummary.CleanPrice = results.askClean;
    bondSummary.DirtyPrice = results.askDirty;
    bondSummary.CouponRatePct = 100*results.couponRate;
    bondSummary.CouponFreq = results.freq;
    bondSummary.SpreadDur = spreadDur;
    bondSummary.SpreadBPV = spreadBPV;

    bondSummary.NextCouponDate = couponDateNext;

    bondSummary.MacDur = macaulayDur;
    bondSummary.ModDur = modDur;
    bondSummary.EffDur = effDur;
    bondSummary.BPV = bpv;
    bondSummary.Convexity = convexity;

    end

    function P = price_with_curve_shift(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,shift)
    [~,cfAmounts,t] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);
    % curve yields
    y = curve_yield(t,params,curveObj) + shift;
    df = curve_df_from_yield(t,y,params.compounding);
    P = sum(cfAmounts.*df);
    end

    function nextDate = next_coupon_date(settleDate,maturityDate,freq)
    monthsStep = 12/freq;
    d = maturityDate;
    prev = maturityDate;
    
    while d > settleDate
        prev = d;
        d = d - calmonths(monthsStep);
    end

    nextDate = prev;
    end

    function plot_bond_summary_table(bondSummary,curveModel)
    T = bondSummary;
    T.CouponRatePct = round(T.CouponRatePct,4);
    T.MacDur = round(T.MacDur,4);
    T.ModDur = round(T.ModDur,4);
    T.EffDur = round(T.EffDur,4);
    T.BPV = round(T.BPV,4);
    T.Convexity = round(T.Convexity,4);
    T.SpreadDur = round(T.SpreadDur,4);

    if isstring(T.Name); T.Name = cellstr(T.Name);end
    if isdatetime(T.SettleDate); T.SettleDate = cellstr(datestr(T.SettleDate,'yyyy-mm-dd'));end
    if isdatetime(T.Maturity); T.Maturity = cellstr(datestr(T.Maturity,'yyyy-mm-dd'));end
    if isdatetime(T.NextCouponDate); T.NextCouponDate = cellstr(datestr(T.NextCouponDate,'yyyy-mm-dd'));end

    C = table2cell(T);

    f = figure('Name','Bond Attribute Summary','Color','w');
    t = uitable(f,'Data',C, ...
        'ColumnName',T.Properties.VariableNames, ...
        'Units','normalized','Position',[0.02 0.02 0.96 0.96]);
    t.ColumnWidth = 'auto';

    t.FontSize = 11;
    t.ColumnWidth = 'auto';

    annotation(f,'textbox',[0.02 0.94 0.96 0.05], ...
        'String',sprintf("Bond Analytics Summary (%s curve)",curveModel),'BackgroundColor','w', ...
        'EdgeColor','none','HorizontalAlignment','center', ...
        'FontSize',14,'FontWeight','bold');
    end

    function P = price_bond_with_spread(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,spread)
    [~,cfAmounts,t] = bond_cashflows_dates(settleDate,maturityDate,couponRate,freq,face,dayCount);
    y_bench = curve_yield(t,params,curveObj);
    y = y_bench + spread;
    df = curve_df_from_yield(t,y,params.compounding);
    P = sum(cfAmounts.*df);
    end

    function [Dspr,BPVspr] = spread_duration_bpv(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount)
    bump = 1e-4;
    P0 = price_bond_with_spread(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,0);
    P_up = price_bond_with_spread(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,+bump);
    P_dn = price_bond_with_spread(settleDate,maturityDate,couponRate,freq,face,params,curveObj,dayCount,-bump);
    Dspr = (P_dn-P_up)/(2*P0*bump);
    BPVspr = (P0-P_up);
    end

    function curveObj = build_pchip_curve_from_treasury_quotes(billWeeks,billYields,bondYears,bondYields)
    tBills = billWeeks(:)/52;
    yBills = billYields(:);

    tBonds = bondYears(:);
    yBonds = bondYields(:);

    tNodes = [tBills;tBonds];
    yNodes = [yBills;yBonds];

    [tNodes,idx] = sort(tNodes);
    yNodes = yNodes(idx);

    [tNodes,uniqIdx] = unique(tNodes,'stable');
    yNodes = yNodes(uniqIdx);

    curveObj = struct();
    curveObj.tNodes = tNodes;
    curveObj.yNodes = yNodes;
    curveObj.type = "PCHIP_Treasury";
    end

    function y = tbill_discount_to_simple_yield(discYield,daysToMat)
    discYield = discYield(:);
    daysToMat = daysToMat(:);

    P_over_F = 1 - discYield .* daysToMat/360;
    y = (1./P_over_F-1).*(360./daysToMat);
    end

    function plot_curve(curveObj)
    tt = linspace(min(curveObj.tNodes),max(curveObj.tNodes),400)';
    yy = interp1(curveObj.tNodes,curveObj.yNodes,tt,'pchip','extrap');

    figure('Color','w','Name','Treasury Benchmark Curve (PCHIP)');
    plot(tt,100*yy,'LineWidth',2);
    hold on;
    scatter(curveObj.tNodes,100*curveObj.yNodes,60,'filled');
    grid on;
    xlabel('Maturity (years)');
    ylabel('Yield (%)');
    title('Benchmark Yield Curve (PCHIP)');
    end
