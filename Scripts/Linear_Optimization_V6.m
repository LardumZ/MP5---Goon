 %% V6 - Identification directly on the horizontal-equilibrium A matrix
% Requires MATLAB R2020b or newer and Optimization Toolbox (lsqnonlin).
% No Signal Processing Toolbox. All angles in the ODE are radians.
% Parameter vector: [Btheta; mp*xp; mp*yp+mb*yb; Jbo+Jp+mb*yb^2].
% The products/sums are identified, not the individual factors. MATLAB
% names use underscores for products and _plus_ for sums.
% ONE constant A matrix per candidate parameter vector, at x0=-mp_xp/mb.
% I0=Jbo_plus_Jp_plus_mb_yb2+mb*x0^2. Fixed-block tests do not excite motor dynamics.
% Static signs below are inferred, not independently confirmed.
clear; clc; close all;

%% 0. Settings and known physical quantities
mb = 5.540;       % Block and slider mass [kg]
g = 9.81;         % Gravity [m/s^2]
positionSign = 1; % Positive x is away from the motor
angleSign = -1;   % CSV is clockwise-positive; model is CCW-positive
angleOffset = 22.3375; % provisional offset inferred from previously viewed CSV tails
expectedX_mm=[-78;-42;0;32;65;112;158;197]; % n prefix = motor side
staticX=[0;32;65;112;158;197]/1000*positionSign;
staticAngle=[10.22;6.90;0.026;-8.80;-14.80;-21.50]; % assumed model signs
horizontalDistance_mm=63; % direction unresolved; do not constrain with it
lb=[0;-1;-15.54;0.1264785]; ub=[5;1;-0.8533;7.54]; % Provisional physical search bounds
% Preprocessing and optimization settings
cfg.peakProm = 0.25;         % Minimum turning-point prominence [deg]
cfg.peakWindow = 0.20;       % Peak detection window [s]
cfg.minDuration = 0.8;       % Minimum retained duration [s]
cfg.minSamples = 25;         % Minimum retained sample count
cfg.releaseTolerance = 0.5; % Release detection threshold [deg]
cfg.staticWeight = 1;        % Relative static residual weight (Combined)
cfg.huber_deg = 2;           % Robust loss transition [deg]
cfg.nStarts = 6;             % Number of initial guesses per fit
cfg.savePlots = true;
% Each run has equal total dynamic weight; static block has weight cfg.staticWeight.
% Robust loss is used for all newly fitted models; validation uses plain RMSE.
folder=uigetdir(pwd,'Select folder containing original CSV experiments');
if isequal(folder,0), return; end
out=fullfile(folder,'Optimization_results_V6');
if ~exist(out,'dir'), mkdir(out); end
assert(exist('lsqnonlin','file')==2,'Optimization Toolbox is required.');
opts=optimoptions('lsqnonlin','Display','off','MaxIterations',200, ...
 'MaxFunctionEvaluations',5000,'FunctionTolerance',1e-8,'StepTolerance',1e-8, ...
 'FiniteDifferenceStepSize',1e-4);
odeOpts=odeset('RelTol',1e-7,'AbsTol',1e-9);
%% 1. Static identification: linear least squares
% At rest, angular velocity and acceleration are zero. The angular ODE gives
% tan(theta_e) = (mp*xp + mb*x)/(mp*yp + mb*yb).
% Fit tan(theta_e) = slope*x + intercept by ordinary least squares (\).
% Then mp*yp+mb*yb = mb/slope and mp*xp = intercept*mb/slope.
% This separates gravity from inertia and damping; neither affects equilibrium.
% The physical angle signs are inferred and therefore remain provisional.
regressionCoefficients = [staticX, ones(size(staticX))] \ tand(staticAngle);
slope = regressionCoefficients(1);
intercept = regressionCoefficients(2);
mp_yp_plus_mb_yb_static = mb/slope;
mp_xp_static = intercept*mp_yp_plus_mb_yb_static;
assert(mp_yp_plus_mb_yb_static<0,'Static signs/position convention imply unstable vertical moment.');
staticPred=eqAngle([0;mp_xp_static;mp_yp_plus_mb_yb_static;1],staticX,mb); % physical static reference, retained from V5.1
staticTable=table(1000*staticX,staticAngle,rad2deg(staticPred), ...
 rad2deg(staticPred)-staticAngle,'VariableNames',{'Position_mm','AssumedSignedAngle_deg','Regression_deg','Error_deg'});
writetable(staticTable,fullfile(out,'static_regression.xlsx'));
fprintf('Static mp*xp = %.6f kg*m\n',mp_xp_static);
fprintf('Static mp*yp + mb*yb = %.6f kg*m\n',mp_yp_plus_mb_yb_static);
fprintf('Horizontal equilibrium x = %.2f mm\n',-1000*mp_xp_static/mb);
p0=[0.851;mp_xp_static;mp_yp_plus_mb_yb_static;0.587];
assert(all(p0>=lb & p0<=ub),'Static initial values outside configured bounds.');
%% 2. Import and audit; repetition 5 ALWAYS held out
files=dir(fullfile(folder,'Fors*.csv')); assert(~isempty(files),'No Fors*.csv files found.');
% Prefer canonical filename over copy with suffix (1), and never fit duplicates.
[~,order]=sort(cellfun(@length,{files.name})); files=files(order);
runs=struct([]); seen=strings(0,1); skippedName=strings(0,1); skippedReason=strings(0,1);
for k=1:numel(files)
 try
  r=loadRun(fullfile(files(k).folder,files(k).name),files(k).name,positionSign,cfg);
  key=sprintf('%.9g|%.9g|%d',r.x,r.nominal,r.rep);
  if any(seen==string(key)), error('Duplicate position/nominal/repetition key.'); end
  seen(end+1,1)=string(key); %#ok<SAGROW>
  if isempty(runs), runs=r; else, runs(end+1)=r; end %#ok<SAGROW>
 catch ME
  skippedName(end+1,1)=string(files(k).name); skippedReason(end+1,1)=string(ME.message); %#ok<SAGROW>
 end
end
writetable(table(skippedName,skippedReason,'VariableNames',{'File','Reason'}),fullfile(out,'excluded_files.xlsx'));
assert(~isempty(runs),'No usable files. See excluded_files.xlsx.');
n=numel(runs); rep=[runs.rep]'; train=find(rep>=1 & rep<=4); test=find(rep==5);
kind=repmat("Other_not_used",n,1); kind(train)="Training"; kind(test)="Validation";
fprintf('Usable runs: %d; training: %d; validation: %d\n',n,numel(train),numel(test));
if isempty(test), warning('No repetition 5 files: independent validation unavailable.'); end
% Audit signed position coverage separately for training and validation.
runX_mm=1000*[runs.x]';
trainCount=zeros(size(expectedX_mm)); testCount=trainCount;
for j=1:numel(expectedX_mm)
 trainCount(j)=sum(abs(runX_mm(train)-expectedX_mm(j))<1e-6);
 testCount(j)=sum(abs(runX_mm(test)-expectedX_mm(j))<1e-6);
end
coverage=table(expectedX_mm,trainCount,testCount,'VariableNames',{'Position_mm','TrainingRuns','ValidationRuns'});
writetable(coverage,fullfile(out,'position_coverage.xlsx')); disp(coverage);
if any(trainCount==0), warning('Some expected positions have no usable training runs. See position_coverage.xlsx.'); end
if any(testCount==0), warning('Some expected positions have no usable validation runs. See position_coverage.xlsx.'); end
% Preprocessing is offset invariant. Same first turning point for every model.
%% 3. Calibration audit and individual nonlinear identification
% At fixed x, the exact angular equation can be written as
% theta_ddot = -a*theta_dot - b*sin(theta-theta_eq), where
% a = Btheta/I(x), b = Ktheta/I(x), and Ktheta = g*sqrt(...).
% Fit damping ratio, b and equilibrium with nonlinear least squares.
% This reveals the frequency and decay of each run independently of the
% global parameter fit. Absolute Btheta and inertia estimates still depend
% on the static mass moments. These fits are diagnostics, not training data.
% The first reliable turning point has approximately zero angular velocity.
Q=nan(n,3); localRMSE=nan(n,1); localFlag=nan(n,1);
localI=nan(n,1); localB=nan(n,1); tailAngle=nan(n,1);
for k=1:n
 r=runs(k); y=convertAngle(r.raw(r.idx:end),angleSign,angleOffset);
 t=r.t(r.idx:end)-r.t(r.idx); eq0=median(y(t>=max(t)-0.6));
 tailAngle(k)=mean(rad2deg(convertAngle(r.raw(r.t>=r.t(end)-0.6),angleSign,angleOffset)));
 try
  q0=[0.15;30;eq0]; qlo=[0;0.1;eq0-pi/3]; qhi=[0.999;500;eq0+pi/3];
  [q,~,~,flag]=lsqnonlin(@(q)localSim(q,t,y(1),odeOpts)-y,q0,qlo,qhi,opts);
  pred=localSim(q,t,y(1),odeOpts); Q(k,:)=[2*q(1)*sqrt(q(2)),q(2),q(3)];
  localRMSE(k)=rad2deg(sqrt(mean((pred-y).^2))); localFlag(k)=flag;
  K=g*hypot(mp_yp_plus_mb_yb_static,mp_xp_static+mb*r.x);
  localI(k)=K/q(2)-mb*r.x^2; localB(k)=Q(k,1)*K/q(2);
 catch ME, warning('Local fit %s: %s',r.name,ME.message); end
end
fileNames=string({runs.name})'; x=[runs.x]'; nominal=[runs.nominal]';
localZeta=Q(:,1)./(2*sqrt(Q(:,2))); localPeriod=2*pi./sqrt(Q(:,2)-(Q(:,1)/2).^2);
localDelta=Q(:,1).*localPeriod/2;
localTable=table(fileNames,kind,1000*x,Q(:,1),Q(:,2),rad2deg(Q(:,3)),localZeta,localPeriod,localDelta,localI,localB,localRMSE,localFlag, ...
 'VariableNames',{'File','Type','Position_mm','B_over_I','K_over_I','LocalEq_deg','Zeta','Period_s','LogDecrement','Jbo_plus_Jp_plus_mb_yb2_using_static','B_using_static','RMSE_deg','ExitFlag'});
writetable(localTable,fullfile(out,'local_identification.xlsx'));
rawInitial=arrayfun(@(r)r.raw(1),runs)'; cropTime=arrayfun(@(r)r.t(r.idx),runs)';
calibrationTable = table(fileNames,kind,1000*x,nominal,rawInitial, ...
    angleSign*(rawInitial+angleOffset),tailAngle,cropTime, ...
    'VariableNames',{'File','Type','Position_mm','Nominal_deg','RawInitial_deg', ...
    'CorrectedInitial_deg','TailAngle_deg','CropStart_s'});
writetable(calibrationTable,fullfile(out,'calibration_audit.xlsx'));

%% 4. Global parameter identification
% METHOD 1 - Free: fit all four combinations using only dynamic training runs.
% Purpose: assess what the oscillations alone can identify.
% METHOD 2 - StaticFixed: keep mp*xp and mp*yp+mb*yb at their static estimates.
% Fit only Btheta and Jbo+Jp+mb*yb^2. Purpose: reduce parameter correlation,
% and test whether the independent static measurements explain dynamics.
% METHOD 3 - Combined: fit all four combinations using dynamic AND static errors.
% Purpose: allow measurement uncertainty rather than treating static values as exact.
% All methods use bounded nonlinear least squares (lsqnonlin).
% The state equations are linear, but the parameter-to-output map is nonlinear.
% Each dynamic prediction uses the SAME A matrix at horizontal equilibrium.
% Static regression and penalty retain the physical static relation of V5.1
% to isolate the effect of replacing the dynamic model. This is a hybrid
% static/dynamic identification, not a fully linear static model.
% Multiple starting points reduce dependence on one initial guess; they do not
% guarantee a global optimum. Pseudo-Huber loss limits large dynamic residuals;
% each training run is equally weighted. Static weight is a chosen tuning value.
% Repetition 5 is never used in these optimization objectives.
% The chosen calibration was informed by previously viewed validation data.
models=struct('name',{},'offset',{},'p',{},'flag',{},'loss',{}, ...
    'rank',{},'cond',{},'nFree',{});
plans={"Free",angleOffset,1:4,0; ...
       "StaticFixed",angleOffset,[1 4],0; ...
       "Combined",angleOffset,1:4,cfg.staticWeight};
rng(42,'twister');
for j=1:size(plans,1)
 name=plans{j,1}; offset=plans{j,2}; free=plans{j,3}; sw=plans{j,4};
 base=p0; m=struct('name',name,'offset',offset,'p',nan(4,1),'flag',NaN,'loss',NaN,'rank',NaN,'cond',NaN,'nFree',numel(free));
 if isempty(train) || (numel(free)==4 && numel(unique(x(train)))<2)
  warning('%s skipped: insufficient distinct training positions.',char(name)); models(end+1)=m; continue;
 end
 fun=@(q)globalResidual(insertP(base,free,q),runs,train,offset,angleSign,mb,g,staticX,staticAngle,sw,cfg,odeOpts);
 best=Inf; bestQ=[]; bestJ=[]; bestFlag=NaN;
 for s=1:cfg.nStarts
  q0=base(free);
  if s>1
   q0=q0.*exp(0.45*randn(size(q0)));
  end
  q0=min(ub(free)-1e-8,max(lb(free)+1e-8,q0));
  try
   [q,loss,~,flag,~,~,J]=lsqnonlin(fun,q0,lb(free),ub(free),opts);
   if flag>0 && isfinite(loss) && loss<best, best=loss; bestQ=q; bestJ=J; bestFlag=flag; end
  catch ME, warning('%s start %d: %s',char(name),s,ME.message); end
 end
 if ~isempty(bestQ)
  m.p=insertP(base,free,bestQ); m.flag=bestFlag; m.loss=best;
  % Dimensionless sensitivity to relative parameter perturbations.
  sv=svd(bestJ*diag(max(abs(bestQ),1e-6)),'econ');
  m.rank=sum(sv>max(sv)*1e-6); m.cond=sv(1)/max(sv(end),realmin);
  fprintf('%s: p=[%.6g %.6g %.6g %.6g], rank %d/%d\n',char(name),m.p,m.rank,m.nFree);
 end
 models(end+1)=m;
end
%% 5. Parameter tables and static checks
% Rows are methods; columns are the physical parameter combinations.
% No failed fit is reported as an identified parameter set.
names=string({models.name})'; P=cat(2,models.p)'; offsets=[models.offset]';
near=abs(P-lb')<=1e-5*(ub'-lb') | abs(P-ub')<=1e-5*(ub'-lb');
parameterTable=table(names,offsets,P(:,1),P(:,2),P(:,3),P(:,4),-1000*P(:,2)/mb, ...
 near(:,1),near(:,2),near(:,3),near(:,4),[models.flag]',[models.loss]',[models.rank]',[models.cond]',[models.nFree]', ...
 'VariableNames',{'Model','Offset_deg','Btheta','mp_xp','mp_yp_plus_mb_yb','Jbo_plus_Jp_plus_mb_yb2','HorizontalEq_mm','BNearBound','mp_xp_NearBound','mp_yp_plus_mb_yb_NearBound','Jbo_plus_Jp_plus_mb_yb2_NearBound','ExitFlag','Objective','SensitivityRank','SensitivityCondition','FreeParameters'});
writetable(parameterTable,fullfile(out,'estimated_parameters.xlsx'));
for j=1:numel(models)
 staticTable.(char(models(j).name))=rad2deg(eqAngle(models(j).p,staticX,mb));
end
writetable(staticTable,fullfile(out,'static_regression.xlsx'));
disp(parameterTable);
% Each row is a separate method; no automatic choice of final constants.

%% 6. Common-window nonlinear and exact controller A-matrix validation
% Hold out repetition 5 from global fitting. Linear predictions use the single
% horizontal-equilibrium A matrix, NOT a local linearization per block position.
% Nonlinear predictions use the same V6 parameters as a cross-model check.
% RMSE measures angular prediction error; R^2 compares with the measured mean.
% Period and logarithmic decrement assess frequency and decay respectively.
% The release-window RMSE is supplementary because release time is approximate.
% Calibration was informed by earlier inspection of repetition 5, so validation
% is retrospective with respect to calibration, not a fully untouched test.
% Plot corrected physical model angles (CCW positive). All methods use
% the same first turning point, initial angle and zero angular velocity.
rows=cell(0,19); % one row per model/run
for k=1:n
 r=runs(k); t=r.t(r.idx:end)-r.t(r.idx); raw=r.raw(r.idx:end);
 if cfg.savePlots, f=figure('Visible','off'); plot(t,angleSign*(raw+angleOffset),'k','LineWidth',1.2,'DisplayName','Measured'); hold on; end
 for j=1:numel(models)
  m=models(j); if any(~isfinite(m.p)), continue; end
  y=convertAngle(raw,angleSign,m.offset);
  yn=simulate(m.p,r.x,t,y(1),0,mb,g,odeOpts,false);
  yl=simulateControllerA(m.p,r.x,t,y(1),0,mb,g,odeOpts);
  [rm,r2]=metrics(y,yn); [rl,r2l]=metrics(y,yl);
  Btheta = m.p(1);
  mp_xp = m.p(2);
  mp_yp_plus_mb_yb = m.p(3);
  Jbo_plus_Jp_plus_mb_yb2 = m.p(4);
  x0 = -mp_xp/mb;
  eq = mb*(r.x-x0)/mp_yp_plus_mb_yb; % equilibrium predicted by A
  Ktheta = -g*mp_yp_plus_mb_yb;
  inertia = Jbo_plus_Jp_plus_mb_yb2+mb*x0^2; % constant I0
  z = Btheta/(2*sqrt(Ktheta*inertia)); wn = sqrt(Ktheta/inertia);
  period=NaN; decrement=NaN;
  if z<1, period=2*pi/(wn*sqrt(1-z^2)); decrement=2*pi*z/sqrt(1-z^2); end
  measuredEq=Q(k,3);
  eqError=rad2deg(eq-measuredEq); periodError=100*(period/localPeriod(k)-1);
  decayError=100*(decrement/localDelta(k)-1); if localDelta(k)<1e-6, decayError=NaN; end
  % Approximate release test, separate from the common turning-point window.
  tr=r.t(r.release:end)-r.t(r.release); yr=convertAngle(r.raw(r.release:end),angleSign,m.offset);
  yrel=simulateControllerA(m.p,r.x,tr,yr(1),0,mb,g,odeOpts); [rr,~]=metrics(yr,yrel);
  rows(end+1,:)={m.name,string(r.name),kind(k),1000*r.x,rm,r2,rl,r2l,rad2deg(eq),eqError,period,periodError,z,decrement,decayError,rr,inertia,numel(t),m.offset}; %#ok<SAGROW>
  if cfg.savePlots, plot(t,rad2deg(yl),'DisplayName',char(m.name)); end
 end
 if cfg.savePlots
  xlabel('Time after first turning point [s]'); ylabel('Calibrated model angle [deg]'); grid on;
  title(r.name,'Interpreter','none'); legend(['Measured';cellstr(names(all(isfinite(P),2)))],'Interpreter','none','Location','best');
  saveas(f,fullfile(out,[r.name '.png'])); close(f);
 end
end
if isempty(rows)
 warning('No successful global fit. Review training coverage and optimizer warnings.');
end
validation=cell2table(rows,'VariableNames',{'Model','File','Type','Position_mm','NonlinearRMSE_deg','NonlinearR2','ControllerA_RMSE_deg','ControllerA_R2','ModelEq_deg','LocalEqError_deg','Period_s','PeriodError_pct','Zeta','LogDecrement','DecayError_pct','ControllerA_ReleaseRMSE_deg','I0','Samples','Offset_deg'});
writetable(validation,fullfile(out,'model_validation.xlsx'));
summaryRows=cell(0,8);
for j=1:numel(models)
 for typ=["Training","Validation"]
  ii=string(validation.Model)==models(j).name & string(validation.Type)==typ;
  if ~any(ii), continue; end
  summaryRows(end+1,:)={models(j).name,typ,sum(ii),mean(validation.NonlinearRMSE_deg(ii)),mean(validation.NonlinearR2(ii),'omitnan'),mean(validation.ControllerA_RMSE_deg(ii)),mean(validation.ControllerA_ReleaseRMSE_deg(ii)),sum(validation.Zeta(ii)>=1)}; %#ok<SAGROW>
 end
end
summary=cell2table(summaryRows,'VariableNames',{'Model','Type','Runs','MeanNonlinearRMSE_deg','MeanNonlinearR2','MeanControllerA_RMSE_deg','MeanControllerA_ReleaseRMSE_deg','NonoscillatoryRuns'});
writetable(summary,fullfile(out,'validation_summary.xlsx')); disp(summary);
%% 7. Controller matrix coefficients from each successful fit
% a22 and B(2) are NOT identifiable from stationary-block tests.
% The other known entries of A are unchanged from the mathematical model.
x0 = -P(:,2)/mb;
I0 = P(:,4)+mb*x0.^2;
a41 = -g*mb./I0;
a43 = g*P(:,3)./I0;
a44 = -P(:,1)./I0;
controllerTable = table(names,x0,I0,a41,a43,a44, ...
 'VariableNames',{'Model','x0_m','I0','a41','a43','a44'});
writetable(controllerTable,fullfile(out,'controller_A_coefficients.xlsx'));
disp(controllerTable);
save(fullfile(out,'V6_results.mat'),'models','runs','staticTable','localTable','calibrationTable','validation','summary','parameterTable','cfg','angleOffset','horizontalDistance_mm','mb','g','coverage','expectedX_mm','controllerTable');
fprintf('Results saved to %s\n',out);
% Parameters are available in parameterTable and models in the workspace.
% Example: parameterTable(parameterTable.Model=="StaticFixed",:)
% Do not interpret the last loop's temporary scalar variables as a final fit.
clear Btheta mp_xp mp_yp_plus_mb_yb Jbo_plus_Jp_plus_mb_yb2
%% Local functions
function r=loadRun(path,name,positionSign,cfg)
 tok=regexpi(name,'_([n+-]?\d+(?:[.,]\d+)?)mm_([+-]?\d+(?:[.,]\d+)?)g_(\d+)(?:\s*\(\d+\))?\.csv$','tokens','once');
 assert(~isempty(tok),'Unexpected filename format.');
 positionToken=lower(tok{1});
 if startsWith(positionToken,'n')
  positionToken = ['-' positionToken(2:end)];
 end
 mm = str2double(strrep(positionToken,',','.'));
 assert(isfinite(mm),'Invalid signed block position.');
 nominal = str2double(strrep(tok{2},',','.'));
 rep = str2double(tok{3});
 % Explicit decimal comma and semicolon import; preserve first numeric row.
 M=readmatrix(path,'Delimiter',';','DecimalSeparator',',','NumHeaderLines',0);
 assert(size(M,2)>=4,'Expected four CSV columns.');
 M=M(all(isfinite(M(:,[1 2 4])),2),:); assert(size(M,1)>=cfg.minSamples,'Too few finite samples.');
 t=M(:,1); raw=M(:,2); pos=M(:,4);
 assert(all(diff(t)>=0),'Time stamps not monotonic.'); [t,ix]=unique(t,'stable'); raw=raw(ix); pos=pos(ix); t=t-t(1);
 assert(max(pos)-min(pos)<=1,'Column 4 indicates block motion >1 mm.');
 s=smoothdata(raw,'movmean',5); init=median(s(1:min(3,end)));
 move=find(abs(s-init)>cfg.releaseTolerance,1); assert(~isempty(move),'No detected release.');
 release=max(1,move-2); dt=median(diff(t)); w=max(2,round(cfg.peakWindow/dt)); idx=[];
 for k=max(move+1,w+1):numel(t)-w
  left=s(k-w:k-1); right=s(k+1:k+w);
  isMax=s(k)>=s(k-1)&&s(k)>s(k+1)&&s(k)-max(min(left),min(right))>=cfg.peakProm;
  isMin=s(k)<=s(k-1)&&s(k)<s(k+1)&&min(max(left),max(right))-s(k)>=cfg.peakProm;
  if isMax||isMin
   % refine to nearby raw extremum, preserving a physically meaningful turning point
   jj=max(2,k-2):min(numel(t)-1,k+2); if isMax, [~,a]=max(raw(jj)); else, [~,a]=min(raw(jj)); end
   idx=jj(a); break;
  end
 end
 assert(~isempty(idx),'No reliable post-release turning point.');
 assert(numel(t)-idx+1>=cfg.minSamples && t(end)-t(idx)>=cfg.minDuration,'Insufficient data after turning point.');
 r=struct('name',name,'x',positionSign*mm/1000,'nominal',nominal,'rep',rep,'t',t,'raw',raw,'idx',idx,'release',release);
end
function y = convertAngle(raw,s,c)
 % Apply CSV offset before converting clockwise to CCW and radians.
 y = deg2rad(s*(raw+c));
end
function e = eqAngle(p,x,mb)
 % Stable hanging equilibrium, with mp_yp_plus_mb_yb < 0.
 mp_xp = p(2);
 mp_yp_plus_mb_yb = p(3);
 e = atan2(-(mp_xp+mb*x),-mp_yp_plus_mb_yb);
end
function p = insertP(base,free,q)
 p = base;
 p(free) = q;
end
function y=localSim(q,t,y0,op)
 [~,z]=ode45(@(~,z)[z(2);-2*q(1)*sqrt(q(2))*z(2)-q(2)*sin(z(1)-q(3))],t,[y0;0],op); y=z(:,1);
end
function y=simulate(p,x,t,y0,w0,mb,g,op,~)
 % Parameter order: [Btheta; mp_xp; mp_yp_plus_mb_yb; Jbo_plus_Jp_plus_mb_yb2].
 Btheta = p(1);
 mp_xp = p(2);
 mp_yp_plus_mb_yb = p(3);
 Jbo_plus_Jp_plus_mb_yb2 = p(4);
 I = Jbo_plus_Jp_plus_mb_yb2 + mb*x^2;
 fun=@(~,z)[z(2);(-Btheta*z(2)+g*mp_yp_plus_mb_yb*sin(z(1)) ...
      -g*(mp_xp+mb*x)*cos(z(1)))/I];
 [~,z]=ode45(fun,t,[y0;w0],op); y=z(:,1);
end
function r=globalResidual(p,runs,train,offset,sgn,mb,g,sx,sa,sw,cfg,op)
 r=[];
 for k=train(:)'
  a=runs(k); t=a.t(a.idx:end)-a.t(a.idx); y=convertAngle(a.raw(a.idx:end),sgn,offset);
  pred=simulateControllerA(p,a.x,t,y(1),0,mb,g,op); e=rad2deg(pred-y);
  % Stable pseudo-Huber residual: squared residual equals robust loss.
  e=e.*sqrt(2./(sqrt(1+(e/cfg.huber_deg).^2)+1));
  r=[r;e/sqrt(numel(e)*numel(train))]; %#ok<AGROW>
 end
 if sw>0, r=[r;sqrt(sw/numel(sa))*(rad2deg(eqAngle(p,sx,mb))-sa)]; end
end
function [rm,r2]=metrics(y,p)
 e=p-y; rm=rad2deg(sqrt(mean(e.^2))); den=sum((y-mean(y)).^2); r2=NaN;
 if den>eps, r2=1-sum(e.^2)/den; end
end

function y=simulateControllerA(p,x,t,y0,w0,mb,g,~)
 % Exact fourth row of the horizontal-equilibrium state-space model.
 % Delta x is constant and xdot=0 during these experiments; input is zero.
 % Solve the resulting constant-coefficient angular equation analytically.
 Btheta=p(1); mp_xp=p(2); mp_yp_plus_mb_yb=p(3);
 Jbo_plus_Jp_plus_mb_yb2=p(4);
 x0=-mp_xp/mb;
 I0=Jbo_plus_Jp_plus_mb_yb2+mb*x0^2;
 a41=-g*mb/I0; a43=g*mp_yp_plus_mb_yb/I0; a44=-Btheta/I0;
 % ddtheta = a41*(x-x0)+a43*theta+a44*dtheta.
 % Shift to the equilibrium predicted by this SAME matrix at fixed x.
 thetaEq=-a41*(x-x0)/a43;
 d=y0-thetaEq; alpha=-a44/2; discriminant=alpha^2+a43;
 t=t(:); t=t-t(1);
 if abs(discriminant)<1e-10
  y=thetaEq+exp(-alpha*t).*(d+(w0+alpha*d)*t);
 elseif discriminant<0
  wd=sqrt(-discriminant);
  y=thetaEq+exp(-alpha*t).*(d*cos(wd*t)+(w0+alpha*d)/wd*sin(wd*t));
 else
  root=sqrt(discriminant); r1=-alpha+root; r2=-alpha-root;
  c1=(w0-r2*d)/(r1-r2); c2=d-c1;
  y=thetaEq+c1*exp(r1*t)+c2*exp(r2*t);
 end
end
