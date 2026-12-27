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
    check("M3U",parse('#EXTM3U\n#EXTINF:-1,Station\n'+video)['items'][0]['title']=='Station')
    check("HLS",parse('#EXTM3U\n#EXT-X-TARGETDURATION:5\n')['streams']==[base])
    check("untrusted links",not parse(['javascript:alert(1)','http://bad.example.org','https://127.0.0.1/','https://localhost/','https://z:x@bad.example.org/'])['pages'])
    check("unsupported site",not parse('<p>Empty</p>')['items'])
    check("result cap",len(parse([{"title":str(n),"url":str(n)} for n in range(500)])['items'])==400)
    check("no network",not seen)
    browser.close()
