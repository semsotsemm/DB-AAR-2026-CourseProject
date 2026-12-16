import {actions,pageActions,captions,status} from './catalog.js';
const $=q=>document.querySelector(q);
const esc=x=>String(x??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const icon=n=>`<i style="--icon:url('/vendor/icons/${n}.svg')"></i>`;
const mode=()=>document.documentElement.dataset.mode;
let chart;
$('#theme').onclick=()=>{
 document.documentElement.dataset.mode=localStorage.lugMode=mode()==='dark'?'light':'dark';
 if(logData)drawLogs();else if(stats)paintStats();else if(chart&&document.getElementById("graph"))draw(...graphArgs);
};
if($('#menu'))$('#menu').onclick=e=>e.currentTarget.setAttribute('aria-expanded',$('#links').classList.toggle('open'));
async function post(url,data={}){
 const read=['overview','action/report-page','action/bank-stats','action/log-stats','action/admin-requests','action/my-requests','action/account-options','action/office-lookup','action/staff-roles','action/staff-requests','action/cards','action/accounts','action/profile'].includes(url);
 let res,result;
 for(let i=0;i<(read?4:1);i++){
   try{
     res=await fetch('/api/'+url,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
     if(read&&res.status>=502&&i<3)throw Error();
     result=await res.json();break;
   }catch{
     if(!read||i===3)throw Error(read?'Не удалось загрузить данные. Проверьте подключение.':'Ответ не получен. Проверьте результат действия перед повтором.');
     await new Promise(resolve=>setTimeout(resolve,[500,1250,2500][i]));
   }
 }
 if(res.status===401 && office) {
   const signIn=role==='client'?'/login':'/employee';
   if(!$('#session-expired'))office.insertAdjacentHTML('afterbegin','<p id="session-expired" role="alert">Сеанс завершён. <a href="'+signIn+'">Войти снова</a></p>');
   throw Error('Сеанс завершён. Войдите снова, чтобы продолжить.');
 }
 if(!res.ok)throw Error(result.error);
 return result;
}
async function submit(form,fn){
 const button=form.querySelector('button:not([type=button])'), output=form.querySelector('output');
 if(button.disabled)return;
 button.disabled=true;output.textContent='Выполняется…';output.className='';
 try{await fn(Object.fromEntries(new FormData(form)),output)}
 catch(e){output.className='error';output.textContent=e.message}
 finally{button.disabled=false}
}
if($('.secret button'))$('.secret button').onclick=e=>{
 const input=$('.secret input'),show=input.type==='password';
 input.type=show?'text':'password';
 e.currentTarget.setAttribute('aria-label',show?'Скрыть пароль':'Показать пароль');
 e.currentTarget.innerHTML=icon(show?'eye-off':'eye');
};
if($('#auth'))$('#auth').onsubmit=e=>{
 e.preventDefault(); const register=location.pathname==='/register';
 submit(e.target,async(data,out)=>{
 const result=await post(register?'register':'login',data);
 if(!register)return location.assign('/bank');
 $('.signup').innerHTML='<article><h1>Анкета № '+esc(result.id)+' принята</h1><p>После проверки данных вы сможете войти по электронной почте и паролю.</p><a href="/login" class="primary">Ко входу</a></article>';
 window.scrollTo(0,0);
 });
};
const series=[['DEPOSIT','Пополнения','#e6a40b'],['TRANSFER','Переводы','#11b889'],['PAYMENT','Платежи','#518df2'],['WITHDRAWAL','Снятие','#eb7197'],['INTEREST','Проценты','#f67738']];
let graphArgs,hidden=new Set();
function draw(labels,points,unit){
 graphArgs=[labels,points,unit];chart?.destroy();
 const slot=$('#graph');
 slot.innerHTML=`<div class="canvas"><canvas aria-label="Суммы операций по категориям"></canvas></div><div class="legend">${series.map(([,n,c],i)=>`<button style="--dot:${c}" data-n="${i}" aria-pressed="${!hidden.has(i)}">${n}</button>`).join('')}</div>`;
 const muted=getComputedStyle(document.body).getPropertyValue('--muted');
 const datasets=series.map(([,label,c],i)=>({label,data:points[i],borderColor:c,backgroundColor:c,borderWidth:2.6,pointRadius:0,pointHoverRadius:4,pointHitRadius:9,tension:.4,cubicInterpolationMode:'monotone',hidden:hidden.has(i)}));
 let highlight=-1;
 const buttons=[...slot.querySelectorAll('button')];
 const focus=n=>{
   if(n===highlight)return;
   highlight=n;
   buttons.forEach((button,i)=>button.classList.toggle('hot',i===n));
   chart.draw();
 };
 const glow={
   id:'highlightSeries',
   beforeDatasetDraw(c,{index,meta}){
     c.ctx.save();
     if(highlight===index){
       c.ctx.shadowColor=series[index][2];
       c.ctx.shadowBlur=14;
       const line=meta.dataset;
       const original=line.options;
       line.options={...original,borderWidth:4.2};
       line.draw(c.ctx,c.chartArea);
       line.options=original;
     }else if(highlight!==-1)c.ctx.globalAlpha=.22;
   },
   afterDatasetDraw(c){c.ctx.restore()}
 };
 chart=new Chart(slot.querySelector('canvas'),{plugins:[glow],type:'line',data:{labels,datasets},options:{
 responsive:true,maintainAspectRatio:false,animation:matchMedia('(prefers-reduced-motion: reduce)').matches?false:{duration:650,easing:'easeOutQuart'},
 interaction:{mode:'index',intersect:false},
 plugins:{legend:{display:false},tooltip:{filter:item=>highlight<0||item.datasetIndex===highlight,callbacks:{label:c=>c.dataset.label+' · '+money(c.raw)+' '+unit}}},
 scales:{x:{grid:{display:false},ticks:{maxTicksLimit:7,color:muted}},y:{beginAtZero:true,ticks:{maxTicksLimit:5,color:muted},grid:{color:mode()==='dark'?'#ffffff14':'#12221a12'}}},
 onHover:(e,_,c)=>{
   let nearest=-1, distance=18;
   for(const meta of c.getSortedVisibleDatasetMetas()){
     const point=meta.dataset.interpolate({x:e.x},'x');
     const gap=Math.abs(e.y-point?.y);
     if(gap<distance){nearest=meta.index;distance=gap}
   }
   focus(nearest);
 }
 }});
 chart.canvas.onmouseleave=()=>focus(-1);
 chart.canvas.addEventListener('touchend',()=>focus(-1));

 for(const b of slot.querySelectorAll('button')){
 const i=+b.dataset.n;
 b.onmouseenter=()=>{if(!hidden.has(i))focus(i)};
 b.onmouseleave=()=>focus(-1);
 b.onclick=()=>{if(hidden.has(i))hidden.delete(i);else hidden.add(i);
 b.setAttribute('aria-pressed',!hidden.has(i));focus(-1);chart.setDatasetVisibility(i,!hidden.has(i));chart.update()};
 }
}
const money=n=>Number(n).toLocaleString('ru-RU',{minimumFractionDigits:2,maximumFractionDigits:2});
if($('#graph'))draw(['Пн','Вт','Ср','Чт','Пт','Сб','Вс'],[[23,46,132,286,185,72,42],[8,32,106,218,131,48,12],[14,25,78,152,98,27,16],[2,14,55,92,62,26,8],[0,9,16,44,25,10,6]],'BYN');
const office=$('#office'),content=$('#content'),dialog=$('dialog');
const {role,page}=office?.dataset||{};
const client=role==='client',admin=role==='admin';
let accounts=[],selected='',days=30;
const run=(key,v)=>post('action/'+key,v);
Object.assign(captions,{CURRENT_BALANCE:'Остаток',CALCULATED_BALANCE:'По операциям',BALANCE_DIFF:'Расхождение',OWNER_NAME_MASKED:'Владелец',FROM_ACCOUNT_NUMBER:'Со счёта',TO_ACCOUNT_NUMBER:'На счёт',ISSUING_COUNTRY:'Страна выдачи',PASSPORT_EXPIRY_DATE:'Паспорт действителен до',DATE_OF_BIRTH:'Дата рождения',GENDER:'Пол',OVERDRAFT_LIMIT:'Овердрафт',TERM_MONTHS:'Срок, мес.',MIN_AMOUNT:'Минимальный взнос',CARD_TYPE_NAME:'Название',CARD_DAILY_LIMIT:'Лимит в сутки',CARD_OPERATION_LIMIT:'Лимит операции',COUNTERPARTY_ACCOUNT_ID:'Второй счёт',DEBT_STARTED_AT:'Возникновение долга',IP_ADDRESS:'IP',ENTITY_ID:'Объект №',EMPLOYEE_ID:'Сотрудник',INTEREST_PRODUCT_CODE:'Тариф',INTEREST_THROUGH:'Проценты начислены по',PASSPORT_MASKED:'Паспорт',COUNTRY_CODE:'Страна',PASSPORT_COUNTRY:'Страна'});
function value(k,v){
 if(v==null)return '—';
 if(typeof v==='string'&&/^\d{4}-\d\d-\d\dT\d\d:/.test(v))return new Date(v).toLocaleDateString('ru-RU');
 if(k==='KYC_VERIFIED')return +v?'Подтверждены':'На проверке';
 if(k==='ACCOUNT_TYPE'&&v==='DEPOSIT')return 'Вклад';
 if(k==='DIRECTION'&&v==='CREDIT')return 'Зачисление';
 if(['AMOUNT','BALANCE','DEBT_AMOUNT'].includes(k))return money(v);
 return esc(/TYPE$|STATUS$|DIRECTION/.test(k)&&Object.hasOwn(status,v)?status[v]:v);
}
const empty='<p>Записей пока нет.</p>';
function records(rows){
 return rows.map(r=>`<dl>${Object.entries(r).filter(([,v])=>v!=null).map(([k,v])=>`<div><dt>${captions[k]||k}</dt><dd>${value(k,v)}</dd></div>`).join('')}</dl>`).join('')||empty;
}
function table(rows){
 if(!rows.length)return empty;
 if(rows.length===1)return records(rows);
 const keys=Object.keys(rows[0]);
 return `<div class="scroll"><table><thead><tr>${keys.map(k=>`<th>${captions[k]||k}</th>`).join('')}</tr></thead><tbody>${rows.map(r=>`<tr>${keys.map(k=>`<td>${value(k,r[k])}</td>`).join('')}</tr>`).join('')}</tbody></table></div>${rows.length===200?'<small>Показаны первые 200 записей</small>':''}`;
}
const controls=keys=>`<div class="tools">${keys.map(k=>`<button data-act="${k}">${icon(actions[k].icon)}${actions[k].title}</button>`).join('')}</div>`;
function accountOptions(){
 return accounts.map(a=>`<option value="${a.ACCOUNT_ID}" ${a.ACCOUNT_ID==selected?'selected':''}>${esc(a.CURRENCY_CODE)} · ${esc(a.ACCOUNT_NUMBER)}</option>`).join('');
}
function setupUpload(form){
 const zone=form.querySelector('.drop'),picker=zone.querySelector('input');
 const preview=form.querySelector('textarea'),info=zone.querySelector('small');
 const out=form.querySelector('output'),send=form.querySelector('.primary');
 let revision=0;
 async function read(files){
   if(!files.length)return;
   const token=++revision;
   const file=files[0];
   preview.value='';send.disabled=true;send.hidden=false;preview.readOnly=true;
   out.textContent='';info.textContent='Чтение файла…';
   try{
     if(files.length!==1)throw Error('Выберите один файл за раз.');
     if(file.size>10*1024*1024)throw Error('Размер файла превышает 10 МБ.');
     const text=await file.text();
     if(token!==revision)return;
     preview.value=text;
     info.textContent=file.name+' · '+Math.ceil(file.size/1024)+' КБ';
   }catch(err){
     info.textContent='Выберите другой файл';
     out.className='error';out.textContent=err.message;
   }finally{
     if(token===revision){send.disabled=false;preview.readOnly=false;picker.value=''}
   }
 }
 picker.onchange=()=>read([...picker.files]);
 zone.ondragover=e=>{e.preventDefault();zone.classList.add('drag')};
 zone.ondragleave=()=>zone.classList.remove('drag');
 zone.ondrop=e=>{e.preventDefault();zone.classList.remove('drag');if(!picker.disabled)read([...e.dataTransfer.files])};
 preview.oninput=()=>{info.textContent='Ввод вручную';send.hidden=false;out.textContent=''};
}
const officeOptions = {
 kind:{CURRENT:'Текущий',SAVINGS:'Сберегательный',DEPOSIT:'Вклад',CREDIT:'Кредитный'},
 status:{ACTIVE:'Действует',FROZEN:'Заморожена',BLOCKED:'Заблокирована',CLOSED:'Закрыта'}
};

function renderOfficeField(action, field, selectedValue) {
 const {key,label,type,placeholder}=field;
 const employee=['manager','director'].includes(role);
 let lookup=employee && ['client','account','card','product','currency'].includes(key) ? key : '';
 if(key==='client' && action==='open-account')lookup='active-client';
 if(key==='account' && ['deposit','cash-withdraw'].includes(action))lookup='cash-account';
 if(key==='account' && ['close','update-limits'].includes(action))lookup='active-account';
 if(action==='create-product' && key==='product')lookup='';
 if(lookup) {
   const hint=key==='account'?'Владелец, IBAN или ID':key==='card'?'Держатель, последние цифры или ID':key==='product'?'Название или код':'ФИО или ID';
   const search=key==='currency'?'':'<label>Поиск — '+label.toLowerCase()+'<input type="search" placeholder="'+hint+'"></label>';
   return '<div data-lookup="'+lookup+'">'+search+'<label>'+label+'<select name="'+key+'" data-default="'+esc(selectedValue)+'" disabled><option>Загрузка…</option></select></label><small aria-live="polite"></small></div>';
 }
 let options=officeOptions[key];
 if(action==='create-product'&&key==='kind')options={SAVINGS:'Сберегательный',DEPOSIT:'Вклад'};
 if(options){
   const choices=Object.entries(options).map(([id,name])=>'<option value="'+id+'" '+(id===selectedValue?'selected':'')+'>'+name+'</option>').join('');
   return '<label>'+label+'<select name="'+key+'"><option value="">Выберите значение</option>'+choices+'</select></label>';
 }
 const input=client&&key==='account'
   ? '<select name="account">'+accountOptions()+'</select>'
   : '<input name="'+key+'" type="'+type+'" placeholder="'+esc(placeholder)+'" value="'+esc(selectedValue)+'">';
 return '<label>'+label+input+'</label>';
}

function setupOfficePickers(form, action) {
 const pickers=[...form.querySelectorAll('[data-lookup]')];
 const button=form.querySelector('button.primary');
 const canSubmit=()=>pickers.every(picker=>{
   const select=picker.querySelector('select');
   return picker.hidden||(!select.disabled&&select.value);
 });
 const updateButton=()=>{button.disabled=!canSubmit()};
 for(const picker of pickers){
   const select=picker.querySelector('select'), search=picker.querySelector('input');
   const hint=picker.querySelector('small');
   const filterProduct=action==='open-account'&&select.name==='product';
   let version=0,timer;
   async function reload(){
     const current=++version;
     picker.hidden=filterProduct&&!['SAVINGS','DEPOSIT'].includes(form.elements.kind.value);
     select.disabled=true;
     if(picker.hidden){select.replaceChildren();updateButton();return}
     const selected=select.value||select.dataset.default;
     select.replaceChildren(new Option('Загрузка…',''));
     hint.textContent='';
     updateButton();
     try{
       const {rows}=await run('office-lookup',{
         lookup:picker.dataset.lookup,search:search?.value,
         kind:filterProduct?form.elements.kind.value:undefined,
         currency:filterProduct?form.elements.currency.value:undefined
       });
       if(current!==version||!form.isConnected)return;
       select.replaceChildren(new Option(rows.length?'Выберите из списка':'Совпадений нет',''));
       for(const row of rows)select.add(new Option(row.OPTION_LABEL,row.OPTION_ID));
       if(rows.some(row=>row.OPTION_ID===selected))select.value=selected;
       select.disabled=!rows.length;
       if(search&&rows.length===50)hint.textContent='Показаны первые 50 вариантов. Уточните поиск.';
     }catch(error){
       if(current!==version||!form.isConnected)return;
       select.replaceChildren(new Option('Список недоступен',''));
       hint.textContent=error.message;
     }finally{
       if(current===version&&form.isConnected)updateButton();
     }
   }
   if(search){
     search.oninput=()=>{version++;select.disabled=true;updateButton();clearTimeout(timer);timer=setTimeout(reload,250)};
     search.onkeydown=event=>{if(event.key==='Enter'){event.preventDefault();clearTimeout(timer);reload()}};
   }
   select.onchange=updateButton;
   if(filterProduct)for(const name of ['kind','currency'])form.elements[name].addEventListener('change',reload);
   reload();
 }
 return canSubmit;
}

const staffRoleLabels = { manager:'Менеджер', director:'Директор' };

async function openStaffRoleForm() {
 const box=$('#form');
 box.innerHTML='<h2>Смена роли сотрудника</h2><p>Загружаем сотрудников…</p>';
 dialog.showModal();
 const heading=box.firstElementChild;
 try {
   const {rows}=await run('staff-roles');
   if(!dialog.open || box.firstElementChild!==heading)return;
   if(!rows.length){box.querySelector('p').textContent='Нет активных сотрудников с доступом к сайту.';return}
   box.innerHTML='<h2>Смена роли сотрудника</h2><form><label>Сотрудник<select name="employee" required></select></label>'+
     '<p data-current-role>Выберите сотрудника, чтобы увидеть его текущую роль.</p>'+
     '<label>Новая роль<select name="newRole" required><option value="">Выберите роль</option>'+
     '<option value="manager">Менеджер</option><option value="director">Директор</option></select></label>'+
     '<p>После смены сотрудник войдёт с тем же логином и паролем в кабинет с новой ролью.</p>'+
     '<button type="submit" class="primary">Назначить роль</button><output role="status"></output></form>';
   const form=box.querySelector('form');
   const employeeSelect=form.elements.employee, roleSelect=form.elements.newRole;
   const currentRole=form.querySelector('[data-current-role]');
   const button=form.querySelector("button[type=submit]");
   const employeeName=row=>[row.LAST_NAME,row.FIRST_NAME,row.FATHER_NAME].filter(Boolean).join(' ');
   employeeSelect.add(new Option('Выберите сотрудника',''));
   for(const row of rows)employeeSelect.add(new Option(employeeName(row)+' · '+row.WEB_LOGIN,row.EMPLOYEE_ID));
   function updateSelection() {
     const row=rows.find(item=>String(item.EMPLOYEE_ID)===employeeSelect.value);
     currentRole.textContent=row?'Текущая роль — '+staffRoleLabels[row.STAFF_ROLE]:'Выберите сотрудника, чтобы увидеть его текущую роль.';
     roleSelect.disabled=!row;
     button.disabled=!row||!roleSelect.value;
   }
   updateSelection();
   employeeSelect.onchange=()=>{roleSelect.value='';form.querySelector('output').textContent='';updateSelection()};
   roleSelect.onchange=()=>{form.querySelector('output').textContent='';updateSelection()};
   form.onsubmit=async event=>{
     event.preventDefault();
     if(!employeeSelect.value||!roleSelect.value)return;
     await submit(form,async (data,output)=>{
       employeeSelect.disabled=true;
       roleSelect.disabled=true;
       try{
         await run('set-role',data);
         const employee=rows.find(item=>String(item.EMPLOYEE_ID)===data.employee);
         employee.STAFF_ROLE=data.newRole;
         roleSelect.value='';
         output.textContent=employeeName(employee)+' — теперь '+staffRoleLabels[data.newRole].toLowerCase()+'.';
       }finally{employeeSelect.disabled=false;roleSelect.disabled=false}
     });
     updateSelection();
   };
 }catch(error){
   if(dialog.open && box.firstElementChild===heading)box.querySelector('p').textContent=error.message;
 }
}

function openForm(k){
 if(dialog.open)return;
 if(k==='set-role'){void openStaffRoleForm();return}
 const a=actions[k];
 $('#form').innerHTML=`<h2>${a.title}</h2><form novalidate>${a.fields.map(f=>f.key==="payload"?`<label class="drop"><input type="file" accept=".json,application/json" aria-label="Выбрать файл JSON">${icon("upload")}<strong>Перетащите JSON сюда</strong><span>Выбрать файл</span><small>Один файл до 10 МБ</small></label><label>Содержимое JSON<textarea name="payload" rows="5" placeholder="Или вставьте JSON вручную" spellcheck="false"></textarea></label>`:renderOfficeField(k,f,a.defaultValues[f.key]??'')).join('')}<button class="primary">${a.button}</button><output></output></form>`;
 if(k==='transfer'||k==='transfer-phone'){
   $('#form form').insertAdjacentHTML('afterbegin','<p>Перевод доступен только между счетами в одной валюте.</p>');
 }
 if($('#form .drop'))setupUpload($('#form form'));
 if(k==='import-json'){
   $('#form h2').textContent='Импорт и экспорт JSON';
   $('#form form').insertAdjacentHTML('beforebegin','<div class="line"><small>Выгрузка операций за последние 90 дней</small><button type="button" class="snapshot">Скачать JSON</button></div><output class="exchange-message"></output>');
   const button=$('.snapshot');
   button.onclick=async()=>{
     button.disabled=true;
     try{
       const r=await run('export-json',{days:90});
       const url=URL.createObjectURL(new Blob([r.json],{type:'application/json'}));
       const a=document.createElement('a');a.href=url;a.download='operations.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),5000);
     }catch(err){$('.exchange-message').textContent=err.message}
     finally{button.disabled=false}
   };
 }
 dialog.showModal();
 const canSubmit=setupOfficePickers($('#form form'),k);
 $('#form form').onsubmit=e=>{
 e.preventDefault();
 if(!canSubmit())return;
 submit(e.target,async(data,out)=>{
 const form=e.target, picker=form.querySelector('[type=file]');
   if(picker){picker.disabled=true;form.elements.payload.readOnly=true}
   let r;
   try{r=await run(k,data)}
   finally{if(picker){picker.disabled=false;form.elements.payload.readOnly=false}}
 if(r.rows){out.innerHTML=table(r.rows);return}
 if(r.json!=null){
 const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([r.json],{type:'application/json'}));a.download=k+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),5000);out.textContent='Выписка скачана';return
 }
 out.textContent='Готово'+(r.id?' · № '+r.id:'')+(r.iban?' · '+r.iban:'')+(r.count!=null?' · Загружено записей: '+r.count:'');
 e.target.querySelector('button').hidden=true;
 if(r.clientCount!=null)out.textContent='Импорт завершён. Клиенты — '+r.clientCount.toLocaleString('ru-RU')+' · Счета — '+r.accountCount.toLocaleString('ru-RU')+' · Операции — '+r.count.toLocaleString('ru-RU');
 if(r.total!=null)out.textContent+=' · Всего строк в базе на момент импорта: '+r.total.toLocaleString('ru-RU');
 if(r.elapsed!=null)out.textContent+=' · '+(r.elapsed/1000).toFixed(2)+' с';
 if(client)await load();
 });
 };
}
function overviewChart(rows,unit){
 const n=days===7?7:10;
 const span=days*86400000/n,start=Date.now()-span*n;
 const labels=Array.from({length:n},(_,i)=>new Date(start+span*(i+1)).toLocaleDateString('ru-RU',{day:'2-digit',month:'2-digit'}));
 const points=series.map(()=>Array(n).fill(0));
 const chartedOperations=new Set();
 for(const r of rows){
 if(chartedOperations.has(r.OPERATION_ID))continue;
 chartedOperations.add(r.OPERATION_ID);
 const ix=series.findIndex(([k])=>k===r.OPERATION_TYPE);
 const j=Math.floor((Date.parse(r.CREATED_AT)-start)/span);
 if(ix>=0&&j>=0&&j<n&&r.OPERATION_STATUS==='COMPLETED')points[ix][j]+=Number(r.AMOUNT);
 }
 draw(labels,points,unit);
}
let logData;
const graphs=new Map();
const actionsRu={INSERT:'Добавление',UPDATE:'Изменение',DELETE:'Удаление',LOGIN_SUCCESS:'Успешный вход',LOGIN_FAILED:'Ошибка входа',FREEZE:'Заморозка',BLOCK:'Блокировка',UNBLOCK:'Разблокировка'};
Object.assign(captions,{PASSWORD_STATE:'Хеш пароля',FAILED_LOGIN_ATTEMPTS:'Ошибок входа',LOGIN_LOCKED_UNTIL:'Блокировка до',ACTIVE_CARDS_COUNT:'Активных карт'});
const period=()=>`<select aria-label="Период" class="period">${[7,30,90].map(n=>`<option value="${n}" ${n===days?'selected':''}>${n} дней</option>`).join('')}</select>`;
function mountReport(report){
 const host=$('#report');
 const [hint,options]={
 clients:['Все статусы',['ACTIVE','PENDING','CLOSED','FROZEN','BLOCKED']],
 audit:['Все действия',Object.keys(actionsRu)],
 operations:['Все операции',series.map(s=>s[0])],
 accounts:['Все типы',['CURRENT','SAVINGS','CREDIT','DEPOSIT']],
 balances:['Все валюты',['BYN','USD','EUR','RUB']]
 }[report];
 const name=k=>actionsRu[k]||(report==='accounts'&&k==='DEPOSIT'?'Вклад':status[k]||k);
 host.innerHTML=`<div class="filters"><input type="search" placeholder="Поиск по таблице" aria-label="Поиск по таблице"><select aria-label="Фильтр"><option value="">${hint}</option>${options.map(k=>`<option value="${k}">${name(k)}</option>`).join('')}</select>${report==='operations'?period():''}<button class="reset">Сбросить</button></div><div class="results" aria-live="polite"></div>`;
 const area=host.querySelector('.results'),search=host.querySelector('input'),select=host.querySelector('select');
 const initial=['operations','audit'].includes(report)?'desc':'asc';
 let sort='',direction=initial,skip=0,timer,version=0;
 function display(k,v,row){
   if(k==='KYC_VERIFIED'&&v==='0'&&row.USER_STATUS==='CLOSED')return 'Не подтверждены';
   if(k==='ACTION_TYPE')return actionsRu[v]||esc(v);
   if(k==='PASSWORD_STATE')return v==='Нет'||v==='Скрыто'?esc(v):`<span class="hash-preview" tabindex="0" title="Фрагмент SHA-256 с солью"><span>••••••••</span><code>${esc(v)}</code></span>`;
   if(k==='GENDER')return v==='M'?'Мужской':'Женский';
   if(v&&['ACTION_TIMESTAMP','CREATED_AT','LOGIN_LOCKED_UNTIL','REGISTERED_AT'].includes(k))return new Date(v).toLocaleString('ru-RU');
   return value(k,v);
 }
 async function reload(){
   const id=++version;
   area.setAttribute('aria-busy','true');
   try{
     const {rows}=await run('report-page',{report,days,skip,sort,direction,query:search.value,filter:select.value});
     if(version!==id)return;
     if(!rows.length){area.innerHTML='<p>Нет записей по заданным условиям.</p>';return}
     const keys=Object.keys(rows[0]).filter(k=>k!=='TOTAL_ROWS'),total=rows[0].TOTAL_ROWS;
     if(!sort)sort=keys[0];
     const left=area.querySelector('.scroll')?.scrollLeft||0;
     area.innerHTML=`<div class="scroll"><table><thead><tr>${keys.map(k=>`<th aria-sort="${k===sort?direction==='asc'?'ascending':'descending':'none'}"><button data-sort="${k}">${captions[k]||k} ${icon(k===sort?direction==='asc'?'arrow-up':'arrow-down':'arrow-up-down')}</button></th>`).join('')}</tr></thead><tbody>${rows.map(r=>`<tr>${keys.map(k=>`<td>${display(k,r[k],r)}</td>`).join('')}</tr>`).join('')}</tbody></table></div><div class="pager"><small>${skip+1}–${skip+rows.length} из ${total.toLocaleString('ru-RU')}</small><button data-step="-25" ${skip?'':'disabled'}>Назад</button><button data-step="25" ${skip+rows.length>=total?'disabled':''}>Далее</button></div>`;
     area.querySelector('.scroll').scrollLeft=left;
   }catch(e){if(id===version)area.textContent=e.message}
   finally{if(id===version)area.removeAttribute('aria-busy')}
 }
 area.onclick=e=>{
   const b=e.target.closest('button');
   if(!b)return;
   if(b.dataset.sort){direction=sort===b.dataset.sort&&direction==='asc'?'desc':'asc';sort=b.dataset.sort;skip=0}
   else skip+=Number(b.dataset.step);
   reload();
 };
 search.oninput=()=>{clearTimeout(timer);skip=0;timer=setTimeout(reload,300)};
 select.onchange=()=>{skip=0;reload()};
 const range=host.querySelector('.period');
 if(range)range.onchange=()=>{days=+range.value;skip=0;reload()};
 host.querySelector('.reset').onclick=()=>{search.value=select.value=sort='';skip=0;direction=initial;reload()};
 reload();
}
const graphNames={DAY:'События по дням',ACTION:'Действия',ACTOR:'Участники'};
function drawLogs(){
 const colors=['#16b887','#5193f7','#efaf32','#ef7499','#fc8246','#45c3d8','#a1bc39','#ec5252'];
 for(const [key,title] of Object.entries(graphNames)){
   graphs.get(key)?.destroy();
   const panel=$('#plot-'+key);
   if(panel.hidden)continue;
   const rows=logData.filter(r=>r.KIND===key),line=key==='DAY',pie=key==='ACTOR';
   const labels=rows.map(r=>line?r.LABEL.slice(5).split('-').reverse().join('.'):actionsRu[r.LABEL]||r.LABEL);
   const color=getComputedStyle(document.body).getPropertyValue('--muted');
   panel.innerHTML=`<h3>${title}</h3>${rows.some(r=>r.QTY)?'<div class="canvas"><canvas aria-label="'+title+'"></canvas></div>':'<p>Событий пока нет.</p>'}`;
   if(!panel.querySelector('canvas'))continue;
   const axis={ticks:{color,precision:0,maxTicksLimit:7},grid:{color:mode()==='dark'?'#ffffff14':'#12221a12'}};
   graphs.set(key,new Chart(panel.querySelector('canvas'),{type:line?'line':pie?'doughnut':'bar',
     data:{labels,datasets:[{label:'Событий',data:rows.map(r=>r.QTY),backgroundColor:line?'#16b88724':colors,borderColor:line?colors[0]:'transparent',borderWidth:line?3:1,fill:line,tension:.32,pointRadius:2,pointHoverRadius:6,borderRadius:pie?0:5,hoverOffset:6}]},
     options:{responsive:true,maintainAspectRatio:false,animation:matchMedia('(prefers-reduced-motion: reduce)').matches?false:{duration:420},indexAxis:line||pie?'x':'y',
     plugins:{legend:{display:pie,position:'bottom',labels:{color,usePointStyle:true,boxWidth:10}}},
     scales:pie?{}:{x:line?axis:{...axis,beginAtZero:true},y:line?{...axis,beginAtZero:true}:{ticks:{color,autoSkip:false},grid:{display:false}}}}
   }));
 }
}
async function logsPage(){
 const saved=localStorage.getItem('integral.logCharts')?.split(',')||Object.keys(graphNames);
 content.insertAdjacentHTML('beforeend',`<div class="log-controls">${period()}${Object.entries(graphNames).map(([k,n])=>`<button data-plot="${k}" aria-pressed="${saved.includes(k)}">${n}</button>`).join('')}</div><div class="log-charts">${Object.keys(graphNames).map(k=>`<article id="plot-${k}" ${saved.includes(k)?'':'hidden'}></article>`).join('')}</div><article><h3>События</h3><div id="report"></div></article>`);
 const range=$('.log-controls select');
 const update=async()=>{
   range.disabled=true;
   mountReport('audit');
   try{logData=(await run('log-stats',{days})).rows;drawLogs()}
   finally{range.disabled=false}
 };
 range.onchange=()=>{days=+range.value;update().catch(e=>{content.textContent=e.message})};
 for(const btn of document.querySelectorAll('[data-plot]'))btn.onclick=()=>{
   const panel=$('#plot-'+btn.dataset.plot);
   panel.hidden=!panel.hidden;btn.setAttribute('aria-pressed',!panel.hidden);
   localStorage.setItem('integral.logCharts',Object.keys(graphNames).filter(k=>!$('#plot-'+k).hidden).join(','));
   if(logData)drawLogs();
 };
 await update();
}
let stats,bar,pie;
async function dashboard(){
 
 content.innerHTML=`<article class="trend"><div class="line"><h3>Обороты в BYN</h3><select id="range" aria-label="Период графиков">${[7,30,90].map(d=>`<option value="${d}" ${d===days?'selected':''}>${d} дней</option>`).join('')}</select></div><div id="graph"></div></article>
 <div class="breakdown"><article><h3>Операции по дням</h3><small id="total"></small><div class="bars"><canvas aria-label="Количество операций по дням"></canvas></div></article>
 <article><h3>Активные счета</h3><small>На текущую дату</small><div class="mix"><div class="disc"><canvas aria-label="Счета по типам"></canvas></div><div id="types"></div></div></article></div>
 <article><h3>Сверка остатков</h3><div id="report"></div></article>`;
 mountReport('balances');
 try{stats=(await run('bank-stats',{days})).rows;paintStats()}
 catch(e){$('#graph').textContent=e.message;$('.breakdown').hidden=true}
 $('#range').onchange=async e=>{
   const select=e.target;
   select.disabled=true;
   try{const result=await run('bank-stats',{days:select.value});days=+select.value;stats=result.rows;paintStats()}
   catch(err){content.textContent=err.message}
   finally{select.disabled=false}
 };
}
function paintStats(){
 bar?.destroy();pie?.destroy();
 const daily=stats.filter(r=>r.DAY_KEY),types=stats.filter(r=>r.KIND);
 const labels=daily.map(r=>r.DAY_KEY.slice(5).split('-').reverse().join('.'));
 draw(labels,series.map(([k])=>daily.map(r=>r[k]??0)),'BYN');
 const color=getComputedStyle(document.body).getPropertyValue('--muted');
 const colors=['#13b68a','#548def','#f0b437','#ed7495'];
 const options={responsive:true,maintainAspectRatio:false,animation:matchMedia('(prefers-reduced-motion: reduce)').matches?false:{duration:550},plugins:{legend:{display:false}}};
 $('#total').textContent='Выполнено за период · '+daily.reduce((sum,r)=>sum+r.QTY,0).toLocaleString('ru-RU');
 bar=new Chart($('.bars canvas'),{type:'bar',data:{labels,datasets:[{label:'Операции',data:daily.map(r=>r.QTY),backgroundColor:'#548def',hoverBackgroundColor:'#18bb89',borderRadius:5,maxBarThickness:30}]},options:{...options,interaction:{mode:'index',intersect:false},scales:{x:{grid:{display:false},ticks:{color,maxTicksLimit:6,maxRotation:0}},y:{beginAtZero:true,ticks:{color,precision:0,maxTicksLimit:5},grid:{color:mode()==='dark'?'#ffffff14':'#12221a12'}}}}});
 const names=types.map(r=>value('ACCOUNT_TYPE',r.KIND));
 pie=new Chart($('.disc canvas'),{type:'pie',data:{labels:names,datasets:[{data:types.map(r=>r.QTY),backgroundColor:colors,borderColor:getComputedStyle(document.body).getPropertyValue('--card'),hoverOffset:7}]},options:{...options,layout:{padding:8}}});
 $('#types').innerHTML=types.map((r,i)=>`<button aria-pressed="true" style="--dot:${colors[i]}">${names[i]} <b>${r.QTY}</b></button>`).join('')||'Нет счетов';
 $('#types').querySelectorAll('button').forEach((b,i)=>{
   b.onclick=()=>{pie.toggleDataVisibility(i);b.setAttribute('aria-pressed',pie.getDataVisibility(i));pie.update()};
   b.onmouseenter=()=>{pie.setActiveElements([{datasetIndex:0,index:i}]);pie.update('none')};
   b.onmouseleave=()=>{pie.setActiveElements([]);pie.update('none')};
 });
}
const requestButton='<button class="primary" data-request="new">Подать заявку на открытие счёта</button>';
let orders=[];
const grades={CLASSIC:'Classic',GOLD:'Gold',PLATINUM:'Platinum'};
const getOrders=async()=>orders=(await run('card-orders')).rows;
const infoButton=(r,type)=>`<button class="client-link" data-request="info-${type}" data-id="${r.REQUEST_ID}">${icon('user-round')}Клиент № ${r.USER_ID}</button>`;
Object.assign(captions,{ACTIVE_ACCOUNTS:'Активных счетов',OVERDUE_ACCOUNTS:'Счетов с просрочкой',DOCUMENT_STATE:'Паспорт'});
function plastic(r={},image=''){
 const kind=r.CARD_TYPE_CODE||'CLASSIC';
 return `<div class="plastic ${esc(kind)} ${image?'custom':''}">
 ${image?`<img src="${esc(image)}" alt="">`:''}
 <div><img src="/integral.svg" alt=""></div>
 <span class="chip"></span>
 <div><b>${esc(grades[kind]||kind)} ${r.CARD_MASKED?'• '+esc(r.CARD_MASKED.slice(-4)):''}</b><b>${esc(r.PAYMENT_SYSTEM||'VISA')}</b></div></div>`;
}
const artURL=r=>r?.CUSTOM_DESIGN?'/api/card-design/'+r.REQUEST_ID:'';
function decisions(r){
 if(client||admin||r.STATUS!=='PENDING')return '';
 return `<button data-request="card-decline" data-id="${r.REQUEST_ID}">Отклонить</button><button class="primary" data-request="card-approve" data-id="${r.REQUEST_ID}">Выпустить карту</button>`;
}
function orderList(){
 return `<article class="queue"><div class="line"><h3>Заявки на выпуск карт</h3><button data-request="reload">${icon('refresh-cw')} Обновить</button></div>
 ${orders.map(r=>`<div class="ticket">
 <div class="thumb">${plastic(r,artURL(r))}</div><div><small>№ ${r.REQUEST_ID} · ${value('CREATED_AT',r.CREATED_AT)}</small>
 ${client?'':infoButton(r,'card')}<strong>${esc(r.HOLDER)} · счёт …${esc(r.ACCOUNT_NUMBER.slice(-6))}</strong><small>Выпуск ${r.ISSUE_FEE} BYN · ${r.MONTHLY_FEE} BYN/мес.${r.NEXT_FEE_ON?" · Списание "+value("CREATED_AT",r.NEXT_FEE_ON):""}</small>
 ${r.REASON?'<small>Причина отказа · '+esc(r.REASON)+'</small>':''}</div>
 <div class="line"><b>${({APPROVED:'Карта выпущена',PENDING:'На рассмотрении',REJECTED:'Отклонена'})[r.STATUS]}</b>${decisions(r)}</div></div>`).join('')||'<p>Заявок пока нет.</p>'}</article>`;
}
let prices=[];
async function cardsPage(){
 const [bank,cards,rates]=await Promise.all([run('accounts'),run('cards'),run('card-prices'),getOrders()]);
 prices=rates.rows;
 accounts=bank.rows.filter(a=>a.ACCOUNT_STATUS==='ACTIVE');
 selected=accounts.find(a=>a.CURRENCY_CODE==='BYN'&&a.ACCOUNT_TYPE!=='DEPOSIT')?.ACCOUNT_ID;
 content.innerHTML=`<article class="offer"><div><h2>Карта с вашим дизайном</h2><p>Выберите Classic, Gold или Platinum. Оставьте фирменное оформление или загрузите свою фотографию.</p>
 ${accounts.length?'<button class="primary" data-request="card-new">Заказать карту</button>':'<p>Для выпуска нужен активный счёт.</p><button class="clear" data-request="card-new">Примерить дизайн</button> <a class="primary" href="/bank/accounts">Перейти к счетам</a>'}</div>
 <img class="cat-banner" src="/assets/cat.png" alt="Карта с котом"></article>
 ${orders.length?orderList():''}
 ${cards.rows.map(c=>`<article class="owned">${plastic(c,artURL(orders.find(o=>o.CARD_ID===c.CARD_ID)))}
 <div><h3>${esc(c.CARD_TYPE_NAME)} · ${value('CARD_STATUS',c.CARD_STATUS)}</h3>
 ${records([{CARD_HOLDER_NAME:c.CARD_HOLDER_NAME,ACCOUNT_NUMBER:c.ACCOUNT_NUMBER,EXPIRY_DATE:c.EXPIRY_DATE,CARD_DAILY_LIMIT:c.CARD_DAILY_LIMIT}])}</div></article>`).join('')}`;
}
async function showApplicant(type,id){
 const box=$('#form');
 box.innerHTML='<h2>Клиент</h2><p>Загрузка…</p>';dialog.showModal();
 const {rows}=await run('applicant',{type,request:id});
 if(!dialog.open||box.querySelector('p')?.textContent!=='Загрузка…')return;
 const card=type==='card',r=(card?orders:requests).find(row=>row.REQUEST_ID==id);
 box.innerHTML=`<h2>Клиент № ${r.USER_ID}</h2><p>${card?'Выпуск карты · '+esc(r.HOLDER):requestTitle(r)}</p>
 ${card?plastic(r,artURL(r)):''}${records(rows)}`;
}
function orderForm(action,id){
 const box=$('#form'),fresh=action==='card-new',ok=action==='card-approve';
 const r=orders.find(o=>o.REQUEST_ID==id);
 let design='',token=0;
 const tryOnly=fresh&&!accounts.length;
 const title=tryOnly?'Примерить дизайн':fresh?'Заказать карту':ok?'Выпустить карту':'Отклонить заявку';
 box.innerHTML=`<h2>${title}</h2><form novalidate>
 ${fresh?`<section class="sample"><div id="preview"></div>
 <div class="grades">${Object.entries(grades).map(([k,n])=>`<label><input type="radio" name="kind" value="${k}" ${k==='CLASSIC'?'checked':''}><span>${n}</span></label>`).join('')}</div>
 <div id="tariff"></div></section><section class="customize">
 <label class="drop"><input type="file" accept="image/jpeg,image/png,image/webp" aria-label="Выбрать картинку"><strong>Перетащите фото или выберите файл</strong><small>JPG, PNG или WebP до 8 МБ</small></label>
 <button type="button" id="catChoice">Выбрать фото с котом</button><button type="button" class="clear" hidden>Вернуть стандартный дизайн</button>
 <label>Счёт<select name="account">${accountOptions()}</select></label>
 <label>Платёжная система<select name="network"><option>VISA</option><option>MASTERCARD</option><option>BELKART</option><option>MIR</option></select></label>
 <label>Имя и фамилия латиницей<input name="holder" placeholder="ALEXEY IVANOV"></label>
 <label>Придумайте ПИН-код<input name="pin" type="password" inputmode="numeric" autocomplete="new-password" placeholder="4 цифры"></label>
 <label>Свой номер карты · по желанию<input name="pan" inputmode="numeric" autocomplete="off"><small></small></label></section>`:
 `<p>Клиент № ${r.USER_ID} · ${esc(r.HOLDER)}<br>Счёт ${esc(r.ACCOUNT_NUMBER)}</p>${plastic(r,artURL(r))}
 ${ok?'':'<label>Причина отказа<textarea name="reason"></textarea></label>'}`}
 <button type="submit" class="primary">${fresh?'Отправить заявку':title}</button><output role="status"></output></form>`;
 dialog.showModal();dialog.scrollTop=0;
 const form=box.querySelector('form');
 if(fresh){
   const drop=form.querySelector('.drop'),picker=drop.querySelector('input'),clear=form.querySelector('.clear');
   const preview=()=>{
     const kind=form.elements.kind.value,net=form.elements.network.value;
     const t=prices.find(p=>p.KIND===kind&&p.NETWORK===net);
     form.querySelector('#preview').innerHTML=plastic({CARD_TYPE_CODE:kind,PAYMENT_SYSTEM:net},design);
     clear.hidden=!design;
     form.querySelector('#catChoice').hidden=!!design;
     if(!tryOnly){
       for(const [key,show] of [['pin',kind!=='CLASSIC'],['pan',kind==='PLATINUM']]){
         const field=form.elements[key];
         field.closest('label').hidden=field.disabled=!show;
         if(!show)field.value='';
       }
       form.elements.pan.placeholder='16 цифр, первая — '+t.PREFIX;
       form.elements.pan.nextElementSibling.textContent='Оставьте пустым, чтобы банк назначил номер.';
     }
     const part=(label,a,b,total)=>`<div><strong>${label}</strong><strong>${total} BYN</strong><small>${grades[kind]} · ${a} BYN + ${net} · ${b} BYN</small></div>`;
     form.querySelector('#tariff').innerHTML=part('При выпуске',t.ISSUE,t.EXTRA,t.ISSUE_TOTAL)+part('В месяц',t.MONTHLY,t.SERVICE_FEE,t.MONTHLY_TOTAL)+
       `<p>${t.MONTHLY_TOTAL?'Списание со счёта в BYN при одобрении. Обслуживание — через месяц, затем ежемесячно.':'Выпуск и обслуживание бесплатны.'}</p>
       <strong>Возможности ${grades[kind]}</strong>
       <p>Лимит на операцию — ${money(t.OPERATION_LIMIT)}, за день — ${money(t.DAILY_LIMIT)} в валюте счёта.</p>
       <p>Свой дизайн без доплаты. ${kind==='CLASSIC'?'Банк покажет ПИН один раз после отправки заявки.':kind==='GOLD'?'Вы выбираете ПИН.':'Вы выбираете ПИН и свободный номер карты.'}</p>`;
   };
   const send=form.querySelector('[type=submit]'),out=form.querySelector('output');
   if(tryOnly){
     for(const field of ['account','holder','pin','pan'])form.elements[field].closest('label').remove();
     send.remove();
     form.onsubmit=e=>e.preventDefault();
     form.insertAdjacentHTML('beforeend','<p>Для заказа карты откройте счёт. Фото для примерки остаётся на вашем устройстве.</p><a class="primary" href="/bank/accounts">Перейти к счетам</a>');
   }
   preview();form.onchange=preview;
   clear.onclick=()=>{token++;design='';picker.value='';send.disabled=false;out.textContent='';preview()};
   const read=async file=>{
     if(!file||picker.disabled)return;
     const seq=++token;
     send.disabled=true;out.textContent='';
     try{
       if(file.size>8*1024*1024||!['image/png','image/jpeg','image/webp'].includes(file.type))throw Error();
       const data=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=reject;reader.readAsDataURL(file)});
       const img=new Image();img.src=data;await img.decode();
       if(seq===token){design=data;preview()}
     }catch{if(seq===token){out.className='error';out.textContent='Выберите изображение JPG, PNG или WebP до 8 МБ.'}}
     finally{if(seq===token){picker.value='';send.disabled=false}}
   };
   form.querySelector('#catChoice').onclick=async()=>{
     try{await read(await (await fetch('/assets/cat-photo.png')).blob())}
     catch{out.textContent='Не удалось загрузить фото.'}
   };
   picker.onchange=()=>read(picker.files[0]);
   drop.ondragover=e=>{e.preventDefault();drop.classList.add('drag')};
   drop.ondragleave=()=>drop.classList.remove('drag');
   drop.ondrop=e=>{e.preventDefault();drop.classList.remove('drag');read(e.dataTransfer.files[0])};
   if(tryOnly)return;
 }
 form.onsubmit=e=>{
   e.preventDefault();
   submit(form,async(data,out)=>{
     const picker=form.querySelector('[type=file]');
     if(picker)picker.disabled=true;
     try{
       const result=await run(fresh?'request-card':ok?'approve-card':'decline-card',{...data,request:id,design:design.split(',')[1]});
       box.innerHTML=`<h2>${fresh?'Заявка № '+result.id+' отправлена':ok?'Карта выпущена':'Заявка отклонена'}</h2>${result.autoPin?'<p>ПИН карты Classic</p><h2>'+esc(result.autoPin)+'</h2><p>Запомните ПИН. После закрытия окна он больше не отобразится.</p>':''}`;
       refresh();
     }finally{if(picker)picker.disabled=false}
   });
 };
}
let registrations=[];
function registrationList(){
 return `<article class="queue"><div class="line"><h3>Подтверждение регистрации · ${registrations[0]?.TOTAL||0}</h3>
 <div class="line">
   <button data-request="registration-history">Последние обработанные</button>
   <button data-request="reload">${icon('refresh-cw')} Обновить</button>
 </div></div>
 ${registrations.map(r=>`<div class="ticket"><div><small>Анкета № ${r.USER_ID} · ${value('REGISTERED_AT',r.REGISTERED_AT)}</small>
 <strong>${esc([r.LAST_NAME,r.FIRST_NAME,r.FATHER_NAME].filter(Boolean).join(' '))}</strong></div>
 <button class="primary" data-request="registration" data-id="${r.USER_ID}">Проверить анкету</button></div>`).join('')||'<p>Новых анкет нет.</p>'}</article>`;
}
async function showRegistrationHistory() {
 const box = $('#form');
 box.innerHTML = '<section class="identity"><h2>Последние обработанные регистрации</h2><p>Загрузка…</p></section>';
 dialog.showModal();
 const history = box.firstElementChild;
 const { rows } = await run('registration-history');
 if (!dialog.open || box.firstElementChild !== history) return;

 const heading = '<h2>Последние обработанные регистрации</h2>';
 if (!rows.length) {
   history.innerHTML = heading + '<p>Обработанных анкет пока нет.</p>';
   return;
 }

 const entries = rows.map(record => `
   <tr>
     <td>${esc(record.USER_ID)}</td>
     <td>${esc([record.LAST_NAME, record.FIRST_NAME, record.FATHER_NAME].filter(Boolean).join(' '))}</td>
     <td>${record.DECISION === 'APPROVED' ? 'Подтверждена' : 'Отклонена'}</td>
     <td>${esc(record.REVIEWED_AT)}</td>
   </tr>`).join('');
 history.innerHTML = heading + `<div class="scroll"><table>
   <thead><tr><th>ID клиента</th><th>ФИО</th><th>Решение</th><th>Обработана</th></tr></thead>
   <tbody>${entries}</tbody>
 </table></div>`;
}

async function reviewRegistration(id){
 const box=$('#form');
 box.innerHTML='<h2>Загрузка анкеты…</h2>';
 dialog.showModal();
 const loading=box.firstChild;
 const {rows}=await run('registration-info',{client:id});
 if(!dialog.open||loading!==box.firstChild)return;
 if(!rows.length){box.textContent='Анкета уже рассмотрена.';refresh();return}
 const fields=names=>'<dl>'+Object.entries(names).map(([k,name])=>`<div><dt>${name}</dt><dd>${esc(rows[0][k]??'—')}</dd></div>`).join('')+'</dl>';
 box.innerHTML=`<section class="identity"><h2>Анкета № ${esc(id)}</h2>
 ${fields({LAST_NAME:'Фамилия',FIRST_NAME:'Имя',FATHER_NAME:'Отчество',BIRTH:'Дата рождения',GENDER:'Пол',CONTACT_PHONE:'Телефон',CONTACT_EMAIL:'Электронная почта'})}
 <h3>Паспорт</h3>
 ${fields({ISSUING_COUNTRY:'Страна выдачи',PASSPORT_NO:'Номер паспорта',PERSONAL_NO:'Личный номер',ISSUED:'Дата выдачи',EXPIRES:'Действителен до'})}
 <form><label hidden>Причина отказа<textarea name="reason" rows="2" placeholder="Какие данные не прошли проверку?"></textarea></label>
 <div class="line"><button type="button">Отклонить</button><button class="primary" type="submit">Подтвердить</button></div><output role="status"></output></form></section>`;
 dialog.scrollTop=0;
 const form=box.querySelector('form'),reason=form.querySelector('label'),toggle=form.querySelector('[type=button]'),save=form.querySelector('[type=submit]');
 toggle.onclick=()=>{
   reason.hidden=!reason.hidden;
   toggle.textContent=reason.hidden?'Отклонить':'Отмена';
   save.textContent=reason.hidden?'Подтвердить':'Подтвердить отказ';
   form.querySelector('output').textContent='';
   if(!reason.hidden){form.elements.reason.focus();dialog.scrollTop=dialog.scrollHeight}
 };
 form.onsubmit=e=>{
   e.preventDefault();
   const approve=reason.hidden;
   submit(form,async data=>{
     toggle.disabled=true;
     try{
       await run('registration-review',{client:id,decision:approve?'APPROVE':'REJECT',reason:approve?null:data.reason});
       if(box.contains(form))box.innerHTML=approve?'<h2>Регистрация подтверждена</h2><p>Клиент может войти в кабинет.</p>':'<h2>Анкета отклонена</h2><p>Учётная запись закрыта. Причина сохранена в логах.</p>';
       refresh();
     }finally{toggle.disabled=false}
   });
 };
}
let requests=[];
const requestTitle=r=>value('ACCOUNT_TYPE',r.ACCOUNT_TYPE)+' · '+esc(r.CURRENCY_CODE)+(r.PRODUCT_NAME?' · '+esc(r.PRODUCT_NAME):'');
async function getRequests(){
 requests=(await run(client?'my-requests':admin?'admin-requests':'staff-requests')).rows;
 if(!client){registrations=(await run('registrations')).rows;await getOrders()}
 const count=(registrations[0]?.TOTAL||0)+(requests[0]?.PENDING_COUNT||0)+(client?0:orders[0]?.PENDING_COUNT||0);
 const link=$('aside a[href="/bank/requests"]');
 if(link){
  link.querySelector('b')?.remove();
  if(count)link.insertAdjacentHTML('beforeend',`<b>${count}</b>`);
 }
 return count;
}
function requestList(){
 const header=`<div class="line"><h3>${client?'Мои заявки':'Заявки на открытие счёта'}</h3><button data-request="reload">${icon('refresh-cw')} Обновить</button></div>`;
 return `<article class="queue">${header}${requests.map(r=>`<div class="ticket">
 <div><small>№ ${r.REQUEST_ID} · ${value('CREATED_AT',r.CREATED_AT)}${client?'':infoButton(r,'account')}</small>
 <strong>${requestTitle(r)}</strong>
 ${r.REASON?'<small>Причина отказа · '+esc(r.REASON)+'</small>':''}
 ${r.ACCOUNT_NUMBER?'<small>'+esc(r.ACCOUNT_NUMBER)+'</small>':''}</div>
 <div class="line"><b>${({APPROVED:'Счёт открыт',PENDING:'На рассмотрении',REJECTED:'Отклонена'})[r.STATUS]}</b>
 ${!client&&!admin&&r.STATUS==='PENDING'?`<button data-request="decline" data-id="${r.REQUEST_ID}">Отклонить</button><button class="primary" data-request="approve" data-id="${r.REQUEST_ID}">Открыть счёт</button>`:''}</div>
 </div>`).join('')||'<p>Заявок пока нет.</p>'}</article>`;
}
function noAccounts(){
 return `<article class="welcome"><h2>У вас пока нет счетов</h2><p>Выберите тип счёта и валюту. Заявку увидят администратор и сотрудники банка. После одобрения менеджером или директором счёт появится здесь.</p>${requestButton}</article>`;
}
async function requestForm(action,id){
 if(action==='registration-history')return showRegistrationHistory();
 if(action==='registration')return reviewRegistration(id);
 if(action==='reload')return refresh();
 if(action.startsWith('info-'))return showApplicant(action.slice(5),id);
 if(action.startsWith('card-'))return orderForm(action,id);
 const r=requests.find(row=>row.REQUEST_ID==id);
 const box=$('#form'),isNew=action==='new',approve=action==='approve';
 if(dialog.open)return;
 const title=isNew?'Открытие счёта':approve?'Открыть счёт':'Отклонить заявку';
 box.innerHTML='<h2>'+title+'</h2><p>Загрузка…</p>';
 dialog.showModal();
 const loading = box.firstElementChild;
 let fields;
 if(isNew){
   const rows=(await run('account-options')).rows;
   if(!dialog.open||box.firstElementChild!==loading)return;
   if(!rows.length){box.innerHTML='<h2>Открытие счёта</h2><p>Сейчас нет доступных счетов или тарифов.</p>';return}
   rows.sort((a,b)=>(b.CHOICE==='CURRENT:BYN')-(a.CHOICE==='CURRENT:BYN'));
   fields=`<label>Тип счёта и валюта<select name="choice">${rows.map(o=>`<option value="${esc(o.CHOICE)}">${requestTitle(o)}${o.RATE!=null?' · '+o.RATE+'% годовых':''}${o.MIN_AMOUNT?' · от '+o.MIN_AMOUNT+' '+esc(o.CURRENCY_CODE):''}</option>`).join('')}</select></label><p>Заявку рассмотрит сотрудник банка. Статус можно проверить в разделе «Счета».</p>`;
 }else{
   fields=`<p>Заявка № ${r.REQUEST_ID} · Клиент № ${r.USER_ID}<br>${requestTitle(r)}</p>`;
   fields+=approve?`<label>Суточный лимит<input name="daily" value="5000"></label><label>Лимит на операцию<input name="limit" value="2000"></label>${r.ACCOUNT_TYPE==='CREDIT'?'<label>Кредитный лимит<input name="credit"></label>':''}`:'<label>Причина отказа для клиента<textarea name="reason"></textarea></label>';
 }
 if(!dialog.open)return;
 box.innerHTML=`<h2>${title}</h2><form novalidate>${fields}<button class="primary">${isNew?'Отправить заявку':title}</button><output role="status"></output></form>`;
 box.querySelector('form').onsubmit=e=>{
   e.preventDefault();
   submit(e.target,async(data,out)=>{
     const result=await run(isNew?'request-account':approve?'approve-request':'reject-request',{...data,request:id});
     e.target.querySelector('button').hidden=true;
     out.textContent=isNew?'Заявка № '+result.id+' на рассмотрении':approve?'Счёт открыт · '+result.iban:'Заявка отклонена';
     refresh();
   });
 };
}
function totalBalances() {
 const centsByCurrency = new Map();
 for(const account of accounts) {
   if(account.ACCOUNT_STATUS==='CLOSED')continue;
   const currency=account.CURRENCY_CODE;
   centsByCurrency.set(currency,(centsByCurrency.get(currency)??0)+Math.round(Number(account.BALANCE)*100));
 }
 return [...centsByCurrency].sort(([a],[b])=>a.localeCompare(b))
   .map(([currency,cents])=>`<span>${money(cents/100)} ${esc(currency)}</span>`).join('');
}

function renderAccountCard(account) {
 return `<article class="account-detail">
   <header><div><h3>${value('ACCOUNT_TYPE',account.ACCOUNT_TYPE)} · ${esc(account.CURRENCY_CODE)}</h3>
   <small>Счёт № ${esc(account.ACCOUNT_ID)} · ${esc(account.ACCOUNT_NUMBER)}</small></div>
   <strong>${money(account.BALANCE)} ${esc(account.CURRENCY_CODE)}</strong></header>
   ${records([account])}
 </article>`;
}

async function loadClientOverview(tools) {
 const data=await post('overview',{account:selected||undefined,days});
 accounts=data.accounts;
 selected=data.account??'';
 if(!accounts.length){
   await getRequests();
   content.innerHTML=noAccounts()+(requests.length?requestList():'');
   return;
 }

 const rows=data.rows;
 const chartCurrencies=data.currency?[data.currency]:[...new Set(accounts.map(account=>account.CURRENCY_CODE))].sort();
 const chartCurrency=chartCurrencies.includes('BYN')?'BYN':chartCurrencies[0];
 content.innerHTML=`<article class="balance"><small>Общий остаток по счетам</small>
   <h2 class="balance-totals">${totalBalances()||'—'}</h2>
   <label class="history-filter">Счёт для истории
   <select id="account"><option value="">Все счета</option>${accountOptions()}</select></label></article>
 ${controls(tools.length?tools:['transfer','transfer-phone','payment'])}
 <article><div class="line"><h3>Обороты</h3>
 <div class="line"><select id="chart-currency" aria-label="Валюта графика">${chartCurrencies.map(currency=>`<option value="${esc(currency)}" ${currency===chartCurrency?'selected':''}>${esc(currency)}</option>`).join('')}</select>
 <select id="days" aria-label="Период">${[7,30,90].map(dayCount=>`<option ${dayCount===days?'selected':''} value="${dayCount}">${dayCount} дней</option>`).join('')}</select></div>
 </div><div id="graph"></div></article>
 <article><h3>История операций</h3>${rows.map(row=>`<div class="movement">${icon(row.DIRECTION==='CREDIT'?'arrow-down-left':'arrow-up-right')}
 <div>${esc(row.DESCRIPTION||status[row.OPERATION_TYPE])}
 <small>${value('CREATED_AT',row.CREATED_AT)} · ${value('OPERATION_STATUS',row.OPERATION_STATUS)} · Счёт № ${esc(row.ACCOUNT_ID)}</small></div>
 <b>${row.DIRECTION==='CREDIT'?'+':'−'}${money(row.AMOUNT)} ${esc(row.CURRENCY_CODE)}</b></div>`).join('')||empty}
 ${rows.length===200?'<p>График и история учитывают первые 200 записей.</p>':''}</article>`;

 $('#account').value=String(selected);
 $('#account').onchange=event=>{selected=event.target.value;refresh()};
 $('#days').onchange=event=>{days=Number(event.target.value);refresh()};
 const drawCurrency=currency=>overviewChart(rows.filter(row=>row.CURRENCY_CODE===currency),currency);
 $('#chart-currency').onchange=event=>drawCurrency(event.target.value);
 drawCurrency(chartCurrency);
}

async function load(){
 if(client&&page==='cards')return cardsPage();
 if(!client){
   if(page==='requests'){await getRequests();content.innerHTML=registrationList()+requestList()+orderList();return}
   getRequests().catch(()=>{});
 }

 if(admin&&page==='overview'){await dashboard();return}
 const tools=pageActions[role][page]||[];

 if(client&&['overview','operations'].includes(page)){
   await loadClientOverview(tools);
   return;
 }
 if(client){
 const rows=(await run(page)).rows;
 if(page==='accounts'){
    accounts=rows;await getRequests();
    content.innerHTML=(rows.length?requestButton:noAccounts())+controls(rows.length?tools:['products'])+
      (requests.length?requestList():'')+rows.map(renderAccountCard).join('');
    return;
  }
 content.innerHTML=controls(tools)+`<article>${records(rows)}</article>`;return;
 }
 if(page==='overview'&&!admin){
 content.innerHTML=Object.entries(pageActions[role]).map(([k,v])=>`<h3>${({clients:'Клиенты',accounts:'Счета',cards:'Карты',rates:'Тарифы'})[k]}</h3>${controls(v)}`).join('');return;
 }
 content.innerHTML=controls(tools);
 if(admin&&page==='exchange'){
   content.innerHTML='<article class="exchange-panel"><h2>Обмен данными JSON</h2><button class="primary" data-act="import-json">Импорт и экспорт</button></article>';
   return;
 }
 if(admin){
 if(page==='audit')return logsPage();
 content.insertAdjacentHTML('beforeend','<article><div id="report"></div></article>');
 mountReport(page);
 }
}
function refresh(){
 content.textContent='Загрузка…';
 load().catch(e=>{
   content.innerHTML='<article><p>'+esc(e.message)+'</p><button class="primary">Повторить загрузку</button></article>';
   content.querySelector('button').onclick=refresh;
 });
}
if($('#logout'))$('#logout').onclick=async()=>{
 try{await post('logout');location.replace('/')}catch(err){alert(err.message)}
};
if(office){
 if(!client)window.addEventListener('focus',()=>{if(!dialog.open){if(page==='requests')refresh();else getRequests().catch(()=>{})}});
 dialog.addEventListener('close',()=>{if($('.identity')||$('#form')?.textContent.includes('ПИН карты Classic'))$('#form').replaceChildren()});
 $('.dismiss').onclick=()=>dialog.close();
 content.onclick=e=>{
 const btn=e.target.closest('[data-request]');
 if(btn){requestForm(btn.dataset.request,btn.dataset.id).catch(err=>{$('#form').textContent=err.message});return}
 const b=e.target.closest('[data-act]');if(b)openForm(b.dataset.act)};
 refresh();
}
window.onpageshow=e=>{if(e.persisted)location.reload()};


