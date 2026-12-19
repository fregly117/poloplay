const $=id=>document.getElementById(id), audio=$('audio');let tracks=[],index=-1,shuffle=false,repeat=false,liked=false;
const dbOpen=()=>new Promise((resolve,reject)=>{const req=indexedDB.open('nocturne-library',1);req.onupgradeneeded=()=>req.result.createObjectStore('tracks',{keyPath:'id'});req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error)});
async function save(file){const db=await dbOpen();return new Promise((resolve,reject)=>{const tx=db.transaction('tracks','readwrite');const item={id:crypto.randomUUID(),name:file.name.replace(/\.[^.]+$/,''),blob:file,type:file.type};tx.objectStore('tracks').put(item);tx.oncomplete=()=>resolve(item);tx.onerror=()=>reject(tx.error)})}
async function load(){try{const db=await dbOpen();const req=db.transaction('tracks').objectStore('tracks').getAll();req.onsuccess=()=>{tracks=req.result;render()}}catch(e){console.warn(e)}}

const KEY_STORE='nocturne_youtube_api_key';
$('ytKey').value=localStorage.getItem(KEY_STORE)||'';
$('saveKey').onclick=()=>{localStorage.setItem(KEY_STORE,$('ytKey').value.trim());$('ytStatus').textContent='API anahtarı bu cihazda kaydedildi.'};
$('ytSearchForm').addEventListener('submit',async e=>{
 e.preventDefault();const q=$('ytQuery').value.trim();const key=localStorage.getItem(KEY_STORE)||$('ytKey').value.trim();
 if(!q)return;
 if(!key){$('ytStatus').textContent='Önce YouTube Data API anahtarını ekle.';return}
 $('ytStatus').textContent='YouTube’da aranıyor…';$('ytResults').innerHTML='';$('ytPlayer').hidden=true;
 try{
  const params=new URLSearchParams({part:'snippet',q:q+' music',type:'video',videoEmbeddable:'true',maxResults:'12',regionCode:'TR',key});
  const response=await fetch('https://www.googleapis.com/youtube/v3/search?'+params);
  const data=await response.json();if(!response.ok)throw new Error(data.error?.message||'YouTube araması başarısız.');
  const items=(data.items||[]).filter(item=>item.id?.kind==='youtube#video'&&item.id?.videoId);
  // Bazı API yanıtlarında yalnızca videoId gelebilir; başlık ve küçük resimleri ayrıca tamamla.
  const missing=items.filter(item=>!item.snippet).map(item=>item.id.videoId);
  if(missing.length){
   const detailParams=new URLSearchParams({part:'snippet',id:missing.join(','),key});
   const detailResponse=await fetch('https://www.googleapis.com/youtube/v3/videos?'+detailParams);
   const detailData=await detailResponse.json();
   if(detailResponse.ok){
    const byId=new Map((detailData.items||[]).map(video=>[video.id,video.snippet]));
    items.forEach(item=>{if(!item.snippet)item.snippet=byId.get(item.id.videoId)});
   }
  }
  $('ytStatus').textContent=items.length?items.length+' sonuç bulundu.':'Sonuç bulunamadı.';
  for(const item of items){
   const id=item.id.videoId,sn=item.snippet||{},videoTitle=sn.title||('YouTube video · '+id),card=document.createElement('button');
   card.type='button';card.className='yt-result';
   const img=document.createElement('img');img.src=sn.thumbnails?.medium?.url||sn.thumbnails?.default?.url||('https://i.ytimg.com/vi/'+encodeURIComponent(id)+'/hqdefault.jpg');img.alt='';
   const info=document.createElement('span'),title=document.createElement('b'),channel=document.createElement('small');
   title.textContent=videoTitle;channel.textContent=sn.channelTitle||'YouTube';info.append(title,channel);card.append(img,info);
   card.onclick=()=>{const p=$('ytPlayer');p.hidden=false;p.innerHTML='';const heading=document.createElement('div');heading.className='yt-playing-title';heading.textContent=videoTitle;const frame=document.createElement('iframe');frame.src='https://www.youtube-nocookie.com/embed/'+encodeURIComponent(id)+'?autoplay=1&playsinline=1&rel=0';frame.title=videoTitle;frame.allow='accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share';frame.allowFullscreen=true;p.append(heading,frame);p.scrollIntoView({behavior:'smooth',block:'nearest'});};
   $('ytResults').append(card);
  }
 }catch(err){$('ytStatus').textContent='Hata: '+err.message}
});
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