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
    check("M3U",parse('#EXTM3U\n#EXTINF:-1,Station\n'+video)['items'][0]['title']=='Station')
    check("HLS",parse('#EXTM3U\n#EXT-X-TARGETDURATION:5\n')['streams']==[base])
    check("extensionless manifest",parse('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=400000\nlow.m3u8\n',"detail")["mediaURL"]==base)
    check("untrusted links",not parse(['javascript:alert(1)','http://bad.example.org','https://127.0.0.1/','https://localhost/','https://z:x@bad.example.org/'])['pages'])
    check("unsupported site",not parse('<p>Empty</p>')['items'])
    check("result cap",len(parse([{"title":str(n),"url":str(n)} for n in range(500)])['items'])==400)
    check("no network",not seen)
    browser.close()
