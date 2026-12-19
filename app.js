const $=id=>document.getElementById(id), audio=$('audio');let tracks=[],index=-1,shuffle=false,repeat=false,liked=false;
const dbOpen=()=>new Promise((resolve,reject)=>{const req=indexedDB.open('nocturne-library',1);req.onupgradeneeded=()=>req.result.createObjectStore('tracks',{keyPath:'id'});req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error)});
async function save(file){const db=await dbOpen();return new Promise((resolve,reject)=>{const tx=db.transaction('tracks','readwrite');const item={id:crypto.randomUUID(),name:file.name.replace(/\.[^.]+$/,''),blob:file,type:file.type};tx.objectStore('tracks').put(item);tx.oncomplete=()=>resolve(item);tx.onerror=()=>reject(tx.error)})}
async function load(){try{const db=await dbOpen();const req=db.transaction('tracks').objectStore('tracks').getAll();req.onsuccess=()=>{tracks=req.result;render()}}catch(e){console.warn(e)}}
$('ytSearchForm').addEventListener('submit',e=>{e.preventDefault();const q=$('ytQuery').value.trim();if(!q)return;const url='https://music.youtube.com/search?q='+encodeURIComponent(q);window.open(url,'_blank','noopener,noreferrer')});
function fmt(s){if(!Number.isFinite(s))return'0:00';return Math.floor(s/60)+':'+String(Math.floor(s%60)).padStart(2,'0')}
function render(){ $('empty').style.display=tracks.length?'none':'flex';$('tracks').innerHTML='';tracks.forEach((t,i)=>{const el=document.createElement('div');el.className='track'+(i===index?' active':'');el.innerHTML='<span class="track-num">'+String(i+1).padStart(2,'0')+'</span><div class="track-name"><b></b><small>LOCAL AUDIO</small></div><button aria-label="Çal">▶</button>';el.querySelector('b').textContent=t.name;el.onclick=()=>play(i);$('tracks').append(el)});if(index>=0&&tracks[index])$('trackTitle').textContent=tracks[index].name}
function play(i){if(!tracks[i])return;index=i;audio.src=URL.createObjectURL(tracks[i].blob);audio.play().catch(()=>{});$('trackArtist').textContent='LOCAL LIBRARY';$('play').textContent='Ⅱ';render()}
function next(){if(!tracks.length)return;let n=shuffle?Math.floor(Math.random()*tracks.length):(index+1)%tracks.length;play(n)}
$('add').onclick=$('addTop').onclick=()=>$('files').click();
$('files').onchange=async e=>{for(const f of e.target.files){if(f.type.startsWith('audio/'))await save(f)}await load();e.target.value=''};
$('play').onclick=()=>{if(index<0){if(tracks.length)play(0);return}if(audio.paused){audio.play();$('play').textContent='Ⅱ'}else{audio.pause();$('play').textContent='▶'}};
$('next').onclick=next;$('prev').onclick=()=>{if(audio.currentTime>3){audio.currentTime=0}else if(index>0)play(index-1);else if(tracks.length)play(tracks.length-1)};
$('shuffle').onclick=()=>{$('shuffle').classList.toggle('active');shuffle=!shuffle};$('repeat').onclick=()=>{$('repeat').classList.toggle('active');repeat=!repeat};
$('like').onclick=()=>{liked=!liked;$('like').textContent=liked?'♥':'♡'};
audio.ontimeupdate=()=>{$('seek').value=audio.duration?audio.currentTime/audio.duration*1000:0;$('elapsed').textContent=fmt(audio.currentTime);$('duration').textContent=fmt(audio.duration)};
$('seek').oninput=()=>{if(audio.duration)audio.currentTime=Number($('seek').value)/1000*audio.duration};
audio.onended=()=>{if(repeat){audio.currentTime=0;audio.play()}else next()};
if('serviceWorker'in navigator)window.addEventListener('load',()=>navigator.serviceWorker.register('./sw.js').catch(()=>{}));load();