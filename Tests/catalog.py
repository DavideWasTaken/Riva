"""Contract tests. All pages are strings and all media URLs use reserved domains."""
from pathlib import Path
import os, json
from playwright.sync_api import sync_playwright

parser = (Path(__file__).resolve().parents[1] / 'Riva' / 'Catalog.js').read_text()
base = "https://watch.example.org/"
video = base + "one.mp4"
count = 0

def check(label, assertion):
    global count
    assert assertion, label
    count += 1
    print("ok", count, label)

with sync_playwright() as runtime:
    browser = runtime.chromium.launch(executable_path=os.getenv("RIVA_CHROMIUM"))
    page = browser.new_page()
    seen = []
    page.on("request", lambda req: seen.append(req.url))
    page.add_script_tag(content=parser)
    def parse(data,mode="read"):
        if isinstance(data,(dict,list)):
            data=json.dumps(data)
        return json.loads(page.evaluate("args => catalog(...args)", [data,base,mode]))
    check("verification page", parse('<form id="challenge-form"></form>').get('verification'))
    check("background check is not a gate", not parse('<script src="/challenge-platform/run"></script><h1>Title</h1>').get('verification'))
    r = parse("""<nav><a href="/film/nav">Ignore</a></nav>
    <a class="ads" href="/film/ad">Ad</a>
    <article><a href="/film/title"><img data-src="/a.jpg" alt="The Bay"></a></article>
    <script>window.executed = true; window.open('https://ad.example.org')</script>
    <a href="/film/title">The Bay</a><a href="javascript:alert(1)">bad</a>
    <form action="/search"><input type="search" name="q"></form>
    <iframe src="https://ads.example.org/no"></iframe><a rel="next" href="?page=2">Next</a>""")
    check("deduplication and ad filtering",len(r["items"])==1)
    check("relative art",r["items"][0]["image"]==base+"a.jpg")
    check("search form",r["search"]==base+"search?q=RIVAQUERY")
    check("pagination",r["next"]==base+"?page=2")
    check("inert document",not page.evaluate("window.executed") and len(browser.contexts[0].pages)==1 and seen==[])
    r=parse({"movies":"/catalog","series":"/tv","other":"/more"})
    check("channel index",set(r['pages'])=={base+"catalog",base+"tv",base+"more"})
    r=parse({"items":[{"title":"Test","links":video+","+base+"two.mov"},{"title":"Sky","url":"/s","isSerieTv":True}]})
    check("multiple streams",len(r['items'][0]['links'])==2)
    check("series type",r["items"][1]["series"])
    r=parse("2x01 - "+video+"\n1x02 - "+video+","+base+"two.mp4\n1x02 - "+video)
    check("episode order and deduplication",len(r["episodes"])==2 and r['episodes'][0]['season']==1 and len(r["episodes"][0]["links"])==2)
    r=parse('<a data-season="2" data-episode="4" href="ep.mov">Home</a><a href="/ep.mp4">S01E08</a>',"detail")
    check("episode anchors", [e['number'] for e in r['episodes']]==[8,4])
    r=parse('<video><source src="/one.mp4"></video>',"detail")
    check("html5 playback",r["streams"]==[video])
    r=parse('<iframe src="https://doubleclick.example.org/embed"></iframe><iframe src="/embed/1"></iframe>',"detail")
    check("embed filter",r["streams"]==[base+"embed/1"])
    r=parse('<script type="application/ld+json">{"@graph":[{"@type":"Movie","name":"South","url":"s","image":{"url":"s.jpg"}}]}</script>')
    check("JSON-LD",r["items"][0]["title"]=="South")
    r=parse('<script id="__NEXT_DATA__" type="application/json">{"props":{"items":[{"title":"West","href":"/west"}]}}</script>')
    check("static page state",r["items"][0]["url"]==base+"west")
    check("URL list",parse(base+'\n'+video)['pages']==[base,video])
    check("plain URL detail",parse(video,"detail")["streams"]==[video])
    check("JSON URL detail",parse([video,video],"detail")["streams"]==[video])
    check("titleless detail",parse({"links":[video]},"detail")["streams"]==[video])
    r=parse({"sources":[{"file":"one.mp4"},{"src":"two.m3u8"},{"url":"javascript:bad()"}]},"detail")
    check("structured media alternatives",r["streams"]==[video,base+"two.m3u8"])
    r=parse({"episodes":[{"season":2,"number":3,"sources":[{"file":"one.mp4"}]},{"seasonNumber":1,"episodeNumber":1,"url":"/ep1"}]},"detail")
    check("structured episode list",[e["links"] for e in r["episodes"]]==[[base+"ep1"],[video]])
    r=parse({"items":[{"name":"Other","links":[video]}]},"detail")
    check("related titles are not playback links",not r["streams"])
    r=parse('<video><source data-src="/one.mp4"></video><video data-src="/two.m4v"></video>',"detail")
    check("lazy video sources",r["streams"]==[video,base+"two.m4v"])
    r=parse('<a href="#" data-season="3" data-episode="2" data-url="/one.mp4">Play</a>',"detail")
    check("placeholder episode link",r["episodes"][0]["season"]==3 and r["episodes"][0]["links"]==[video])
    r=parse('<button data-episode="5" data-season="2" data-link="/watch/5">Go</button>',"detail")
    check("episode button",r["episodes"][0]["links"]==[base+"watch/5"])
    r=parse('<a data-episode="2x03" href="/ep/3">Episode</a><button data-player="/embed/1"></button>',"detail")
    check("explicit player and episode codes",r["streams"]==[base+"embed/1"] and r["episodes"][0]["season"]==2)
    r=parse('<iframe src="about:blank" data-src="/embed/1"></iframe><iframe data-src="/ads/embed/2"></iframe>',"detail")
    check("lazy player and ad filtering",r["streams"]==[base+"embed/1"])
    r=parse('<button data-video="/one.mp4"></button><a data-url="/two.m3u8" href="#">Watch</a>',"detail")
    check("static player buttons",r["streams"]==[video,base+"two.m3u8"])
    r=parse('<div class="ads"><video src="/one.mp4"></video><iframe data-src="/embed/2"></iframe></div><img data-src="/a.png"><a data-url="/other">Other</a>',"detail")
    check("skip ads and non-media attributes",not r["streams"])
    r=parse('<iframe src="/"></iframe><video src="/"></video>',"detail")
    check("HTML self-reference is not media",not r["streams"])
    r=parse('<div class="item"><a href="/movies/">Movies</a><a href="/series">Shows</a><a href="/film/the-bay">The Bay</a></div>')
    check("section menus are not titles",[x["title"] for x in r["items"]]==["The Bay"])
    r=parse('<picture><source type="video/mp4" src="/poster.mp4"></picture><video><source data-lazy-src="/one.mp4?token=1"></video><video data-original="/two.mov"></video>',"detail")
    check("lazy video and picture separation",r["streams"]==[video+"?token=1",base+"two.mov"])
    r=parse('<source type="application/vnd.apple.mpegurl" src="/manifest"><video hidden src="/clip.mp4"></video><object type="video/mp4" data="/media"></object>',"detail")
    check("explicit extensionless sources",r["streams"]==[base+"manifest",base+"media"])
    r=parse('<script type="application/ld+json">{"@type":"Movie","video":[{"name":"Trailer","contentUrl":"teaser.mp4"},{"contentUrl":"one.mp4"}]}</script>',"detail")
    check("structured video arrays",r["streams"]==[video])
    r=parse('<script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"@type":"Movie","contentUrl":"other.mp4"}]}</script>',"detail")
    check("related structured titles are not playback links",not r["streams"])
    r=parse("""<video data-setup='{"sources":[{"src":"/one.mp4"}]}'></video>
        <div data-sources='[{"file":"two.m3u8"}]'></div>
        <script type="application/json" id="player-config">{"sources":[{"url":"three.mov"}]}</script>
        <script type="application/json">{"file":"unrelated.mp4"}</script>
        <div data-player='{"src":"javascript:alert(1)"}'></div>""","detail")
    check("explicit JSON player records only",r["streams"]==[video,base+"two.m3u8",base+"three.mov"])
    r=parse('<meta property="og:video" content="/embed/1"><meta name="twitter:player:stream" content="/one.mp4"><link itemprop="contentUrl" href="/poster.png">',"detail")
    check("direct media before player pages",r["streams"]==[video,base+"embed/1"])
    r=parse('<iframe data-lazy-src="//player.example.org/1"></iframe><iframe data-original="/embed/2"></iframe><iframe src="/help?go=/player/"></iframe>',"detail")
    check("lazy embeds and misleading query parameters",r["streams"]==["https://player.example.org/1",base+"embed/2"])
    r=parse('<button data-embed="/embed/1"></button><a data-video-url="/one.mp4"></a><a type="video/mp4" href="/file/2"></a>',"detail")
    check("alternate player attributes and explicit video type",r["streams"]==[video,base+"embed/1",base+"file/2"])
    r=parse('<a href="/info?poster=one.mp4">640x360</a><a href="/info?ref=S01E01">Info</a><a href="/about?file=one.mp4">About</a>',"detail")
    check("dimensions and queries are not episode or media indicators",not r["episodes"] and not r["streams"])
    r=parse('<div class="trailer"><video src="/one.mp4"></video></div><video src="/ads/clip.mp4"></video><div class="related"><a href="/two.mov">1x02</a></div><video src="https://dev.local./three.mp4"></video>',"detail")
    check("avoid trailers, ads, related episodes and local hosts",not r["streams"] and not r["episodes"])
    opaque = 'https://cdn.example.net/abc/1?mode=inline'
    frame = f'<iframe allowfullscreen title="Video player for Blue" src="{opaque}"></iframe>'
    wrapper = '<div class="player-embed"><div class="ratio">' + frame + '</div></div>'
    r=parse(wrapper,"detail")
    check("opaque URL scoped to its document",r.get("embeddedPage")==opaque and not r["streams"] and not r["items"])
    check("no frame during catalog import",not parse(wrapper).get("embeddedPage"))
    check("unlabelled frame stays excluded",not parse(frame,"detail").get("embeddedPage"))
    check("ambiguous players stay excluded",not parse(wrapper*2,"detail").get("embeddedPage"))
    check("keep only a clearly marked player",parse(wrapper+'<div class="ads">'+wrapper+'</div>',"detail").get("embeddedPage")==opaque)
    for reason,fragment in [
        ("hidden",'<div hidden>'+wrapper+'</div>'),
        ("hidden wrapper",'<div style="display: none">'+wrapper+'</div>'),
        ("sponsored",'<aside>'+wrapper+'</aside>'),
        ("ad path",wrapper.replace('/abc/','/ads/')),
        ("no fullscreen",wrapper.replace('allowfullscreen','')),
        ("trailer",wrapper.replace('Blue','Trailer')),
        ("insecure",wrapper.replace('https://','http://')),
        ("credentials",wrapper.replace('cdn.example.net','user@cdn.example.net')),
        ("local",wrapper.replace('cdn.example.net','127.0.0.1')),
        ("tracking pixel",wrapper.replace('allowfullscreen','allowfullscreen width="1"')),
        ("inline content",wrapper.replace('allowfullscreen','allowfullscreen srcdoc="unrelated"'))]:
        r=parse(fragment,"detail")
        check("reject "+reason+" frame",not r.get('embeddedPage') and not r["streams"])
    r=parse(wrapper+'<video src="/one.mp4"></video>',"detail")
    check("prefer visible direct video",r["streams"]==[video] and not r.get("embeddedPage"))
    selfMedia = '<script type="application/ld+json">{"@type":"VideoObject","name":"Blue","url":"/","contentUrl":"/"}</script>'
    r=parse(selfMedia+wrapper,"detail")
    check("self reference keeps the parent player",r.get("embeddedPage")==opaque and not r["streams"] and not r["items"][0]["links"])
    r=parse(f'<meta property="og:video" content="{opaque}">'+wrapper,"detail")
    check("frame metadata is not standalone media",r.get("embeddedPage")==opaque and not r["streams"])
    listed=wrapper.replace("/abc/","/player/")
    r=parse(listed,"detail")
    check("labeled iframe with player path stays in its parent",r.get("embeddedPage")==opaque.replace("/abc/","/player/") and not r["streams"])
    lazy=wrapper.replace("allowfullscreen",'allow="autoplay; fullscreen"').replace("src=",'src="about:blank" data-src=')
    r=parse(lazy,"detail")
    check("lazy fullscreen attribute",r.get("embeddedPage")==opaque and r.get("deferredFrame") and not r["streams"])
    check("ordinary frame is not deferred",not parse(wrapper,"detail").get("deferredFrame"))
    check("fullscreen denied",not parse(lazy.replace('fullscreen',"fullscreen 'none'"),"detail").get("embeddedPage"))
    check("episode selection stays explicit",not parse(wrapper+'<a data-episode="2" href="ep.mov">Part</a>',"detail").get("embeddedPage"))
    secondary = '<iframe allowfullscreen title="Other" src="https://clips.example.net/embed/2"></iframe>'
    trailer = secondary.replace("Other","Trailer")
    r=parse(wrapper+'<div class="modal">'+trailer+'</div>',"detail")
    check("trailer in a modal cannot replace the main player",r.get("embeddedPage")==opaque and not r["streams"])
    check("standalone trailer is not the title",not parse(trailer,"detail")["streams"])
    for pair in (wrapper+secondary,secondary+wrapper):
        r=parse(pair,"detail")
        check("primary player wins over an unrelated embed",r.get("embeddedPage")==opaque and not r["streams"])
    r=parse(wrapper+secondary+'<meta property="og:video" content="https://clips.example.net/embed/2">',"detail")
    check("secondary frame metadata does not override the player",r.get("embeddedPage")==opaque and not r["streams"])
    r=parse(wrapper+'<iframe src="/one.mp4"></iframe>',"detail")
    check("direct media still preferred over an opaque iframe",r["streams"]==[video] and not r.get("embeddedPage"))
    check("M3U",parse('#EXTM3U\n#EXTINF:-1,Station\n'+video)['items'][0]['title']=='Station')
    check("HLS",parse('#EXTM3U\n#EXT-X-TARGETDURATION:5\n')['streams']==[base])
    check("extensionless manifest",parse('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=400000\nlow.m3u8\n',"detail")["mediaURL"]==base)
    check("untrusted links",not parse(['javascript:alert(1)','http://bad.example.org','https://127.0.0.1/','https://localhost/','https://z:x@bad.example.org/'])['pages'])
    check("unsupported site",not parse('<p>Empty</p>')['items'])
    check("result cap",len(parse([{"title":str(n),"url":str(n)} for n in range(500)])['items'])==400)
    check("no network",not seen)
    browser.close()
