// Invoked only with a string and its final HTTPS URL. Never execute remote JS.
function catalog(text, base, mode = 'read', query = '') {
  const clean = s => typeof s === 'string' ? s.replace(/\s+/g,' ').trim().slice(0,600) : ''
  function link(v) {
    if(typeof v !== 'string'||!v.trim()||/^(#|javascript:|data:)/i.test(v.trim())) return ''
    try {
      const u = new URL(v,base)
      if(u.protocol!=='https:'||u.username||u.password||!u.hostname||
         /(^localhost$|\.localhost$|\.local$|^\[|^\d+\.\d+\.\d+\.\d+$)/i.test(u.hostname)) return ''
      u.hash=''
      return u.href
    } catch {return ''}
  }
  const arr = x => Array.isArray(x)?x:x==null?[]:[x]
  const links = x => [...new Set(arr(x).flatMap(v=>typeof v==='string'?v.split(/,\s*(?=https?:\/\/)/):[]).map(link).filter(Boolean))]
  const playable = x => /\.(mp4|mov|m4v|m3u8)(?:$|[?#])/i.test(x)
  const detail = mode==='detail'
  const current = link(base)
  const out = {items:[],pages:[],streams:[],episodes:[],search:'',next:''}
  const seen = new Set()
  function episode(s,n,name,urls){
    const paths=links(urls)
    if(!paths.length||!Number(n)||out.episodes.length>=800) return
    const season=Number(s)||1, number=Number(n)
    if(!Number.isSafeInteger(season)||!Number.isSafeInteger(number))return
    const prior=out.episodes.find(a=>a.season===season&&a.number===number)
    if(prior)prior.links=links([...prior.links,...paths])
    else out.episodes.push({season,number,title:clean(name),links:paths})
  }
  function card(name,path,img='',summary='',series=false,source=[],eps=[]){
    const title=clean(name), url=link(path), paths=links(source)
    if(!title||(!url&&!paths.length&&!eps.length)||out.items.length>=400)return
    const key=url||paths[0]||title
    if(seen.has(key)) return
    seen.add(key)
    out.items.push({title,url,image:link(img),summary:clean(summary),series:!!series,links:paths,episodes:eps})
  }
  function finish(){
    out.pages=links(out.pages).slice(0,30)
    out.streams=links(out.streams).filter(u=>u!==current||out.mediaURL===current).slice(0,16)
    out.episodes.sort((a,b)=>a.season-b.season||a.number-b.number)
    return JSON.stringify(out)
  }
  const epRE=/(?:S(\d{1,3})\s*E|\b(\d{1,3})x)(\d{1,4})\b/i
  const lines=text.trim().split(/\r?\n/).map(x=>x.trim()).filter(Boolean)
  if(/^#EXTM3U/i.test(text.trim())){
    if(/#EXT-X-(STREAM-INF|TARGETDURATION|MEDIA-SEQUENCE)/.test(text)){
      out.mediaURL=current
      out.streams.push(current)
      card('HLS',base,'','',false,[base])
    }
    else {
      let title='',image=''
      for(const row of lines){
        if(row.startsWith('#EXTINF:')){title=row.slice(row.lastIndexOf(',')+1);image=row.match(/tvg-logo="([^"]+)"/i)?.[1]}
        else if(!row.startsWith('#')){card(title||'Diretta',row,image,'',false,[row]);title=image=''}
      }
    }
    return finish()
  }
  if(lines.some(x=>/^\d+x\d+\s*-\s*https:\/\//i.test(x))){
    for(const row of lines){
      const m=row.match(/^(\d+)x(\d+)\s*-\s*(.+)$/i)
      if(m)episode(m[1],m[2],'',m[3])
    }
    return finish()
  }
  if(lines.length&&lines.every(s=>/^(https:\/\/\S+|#.*)$/i.test(s))){
    out[detail?'streams':'pages']=lines.filter(x=>!x.startsWith('#'))
    return finish()
  }
  function mediaLinks(obj){
    return ['links','stream','sources','file','src','contentUrl','embedUrl'].flatMap(key=>
      arr(obj[key]).map(v=>typeof v==='string'?v:v?.file||v?.src||v?.url))
  }
  function fromJSON(obj,root=false){
    if(!obj||typeof obj!=='object')return
    if(Array.isArray(obj)){
      for(const v of obj.slice(0,500)){
        if(typeof v==='string')out[detail&&root?'streams':'pages'].push(v)
        else fromJSON(v)
      }
      return
    }
    for(const k of ['series','movies','other','channels']) {
      if(typeof obj[k]==='string') out.pages.push(obj[k])
      if(Array.isArray(obj[k]))fromJSON(obj[k])
    }
    if(obj.items)fromJSON(obj.items)
    if(obj.next)out.next=link(obj.next)
    const media=mediaLinks(obj)
    if(detail&&root){
      out.streams=media
      if(playable(obj.url))out.streams.push(obj.url)
      for(const ep of arr(obj.episodes).slice(0,800)){
        if(!ep||typeof ep!=='object')continue
        const urls=links(mediaLinks(ep))
        episode(ep.season||ep.seasonNumber,ep.number||ep.episodeNumber,ep.title||ep.name,urls.length?urls:ep.url)
      }
    }
    if(obj.title||obj.name)card(obj.title||obj.name,obj.url,obj.img||obj.poster||obj.image,obj.description||obj.plot,obj.isSerieTv||obj.series===true,media)
  }
  if(/^[{\[]/.test(text.trim())){try{fromJSON(JSON.parse(text),true);return finish()}catch{}}
  // Detached template: scripts, subframes, images and styles never join the document.
  const tpl=document.createElement('template')
  tpl.innerHTML=text
  const doc=tpl.content, all=(scope,q)=>Array.from(scope.querySelectorAll(q))
  const attr=(el,n)=>el?.getAttribute(n)||''
  const meta=k=>attr(doc.querySelector('meta[property="'+k+'"],meta[name="'+k+'"]'),'content')
  const head=meta('og:title')||doc.querySelector('h1,title')?.textContent||'Video'
  const cover=meta('og:image')||attr(doc.querySelector('video'),'poster')
  const synopsis=meta('og:description')||meta('description')
  function ld(o,depth=0){
    if(!o||depth>9||typeof o!=='object')return
    if(Array.isArray(o)){o.slice(0,400).forEach(i=>ld(i,depth+1));return}
    const types=arr(o['@type'])
    if(types.some(t=>['Movie','TVSeries','VideoObject','TVEpisode'].includes(t))){
      const img=arr(o.image||o.thumbnailUrl)[0]
      const media=links([o.contentUrl,o.video?.contentUrl,o.embedUrl,o.video?.embedUrl])
      if(types.includes('TVEpisode'))episode(o.partOfSeason?.seasonNumber||o.seasonNumber,o.episodeNumber,o.name,media.length?media:o.url)
      else if(o.name&&(o.url||media.length))card(o.name,o.url||media[0],img?.url||img,o.description,types.includes('TVSeries'),media)
      if(mode==='detail'||(!depth&&types.includes('VideoObject'))) out.streams.push(...media)
    }
    if(types.includes('ListItem')&&o.name)card(o.name,o.url,o.image)
    for(const k of ['@graph','itemListElement','item','mainEntity','containsSeason','episode'])ld(o[k],depth+1)
  }
  for(const node of all(doc,'script[type="application/ld+json"]'))try{ld(JSON.parse(node.textContent))}catch{}
  for(const node of all(doc,'script#__NEXT_DATA__,[data-page]')){
    try{
      const data=JSON.parse(attr(node,'data-page')||node.textContent)
      const scan=(o,depth=0)=>{
        if(depth>10||!o||typeof o!=='object')return
        if(o.title||o.name){
          const href=o.url||o.href||o.permalink
          if(href)card(o.title||o.name,href,o.poster||o.image,o.description,o.type==='series'||o.type==='tv')
          if(o.episode_number)episode(o.season_number,o.episode_number,o.title,o.contentUrl||o.url)
        }
        Object.values(o).slice(0,500).forEach(v=>scan(v,depth+1))
      };scan(data)
    }catch{}
  }
  const skip=el=>el.closest('nav,footer,.advertisement,.ads,[rel="sponsored"],[aria-hidden="true"]')
  const firstURL=(el,...names)=>names.map(n=>link(attr(el,n))).find(u=>u&&u!==current)
  const playerURL=u=>u&&!/doubleclick|googlesyndication|\/ads?\/|adservice/i.test(u)&&/player|embed|video|stream/i.test(u)
  for(const el of all(doc,'video,video source,meta[property="og:video"],meta[property="og:video:url"],meta[property="og:video:secure_url"],meta[itemprop="contentUrl"]')){
    if(!skip(el))out.streams.push(firstURL(el,'data-src','src','content'))
  }
  for(const a of all(doc,detail?'a[href],[data-episode],[data-url],[data-link],[data-video],[data-player]':'a[href]')){
    if(skip(a))continue
    const dataURL=detail&&firstURL(a,'data-video','data-url','data-link','data-player')
    const href=firstURL(a,'href')
    const u=playable(href)&&!playable(dataURL)?href:dataURL||href
    if(!u)continue
    if(attr(a,'rel')==='next'){out.next=u;continue}
    const image=a.querySelector('img')
    const name=clean(attr(a,'data-title')||a.querySelector('h2,h3,h4,.title')?.textContent||attr(a,'title')||attr(image,'alt')||a.textContent)
    const number=attr(a,'data-episode')
    const m=number.match(epRE)||name.match(epRE)||decodeURIIfValid(u).match(epRE)
    const num=/^\d+$/.test(number)?number:m?.[3]
    if(num&&detail){
      episode(attr(a,'data-season')||m?.[1]||m?.[2],num,name,u)
      continue
    }
    if(detail){
      if(playable(u)||(dataURL&&playerURL(u)))out.streams.push(u)
      continue
    }
    if(!playable(u)&&!a.closest('article,.poster,.movie,.series,.film,.item,.card,[data-title]')&&!/\/(movie|movies|film|series|serie-tv|serie|tv|watch|video|show|titoli)\//i.test(u)&&!a.querySelector('img[alt]'))continue
    card(name||u.split('/').pop(),u,attr(image,'data-src')||attr(image,'src')||attr(a,'data-poster'),'',!!(m||/\/(serie|tv|show)|stagione/i.test(u)||a.closest('.series')),playable(u)?[u]:[])
  }
  function decodeURIIfValid(s){try{return decodeURI(s)}catch{return s}}
  if(detail&&!links(out.streams).some(u=>u!==current)){
    for(const el of all(doc,'iframe[src],iframe[data-src]')){
      if(skip(el))continue
      const u=firstURL(el,'data-src','src')
      if(playerURL(u))out.streams.push(u)
    }
  }
  if(!out.items.length&&(out.streams.length||out.episodes.length))card(head,base,cover,synopsis,out.episodes.length>0,out.streams,out.episodes)
  const field=doc.querySelector('form input[name="s"],form input[type="search"][name],form[role="search"] input[name]')
  if(field){
    const form=field.closest('form'), action=link(attr(form,'action')||base)
    if(action&&new URL(action).origin===new URL(base).origin&&attr(form,'method').toLowerCase()!=='post'){
      const u=new URL(action)
      if(query)u.searchParams.set(attr(field,'name'),query)
      else u.searchParams.set(attr(field,'name'),'RIVAQUERY')
      out.search=u.href
    }
  }
  return finish()
}
