"""Shared standard code component for Claude-generated collection pages (agent-rdf-memory
howto/code-sample-coloring.ttl, howto/standard-code-query-examples.ttl and howto/query-text-beautification.ttl):
SPARQL, SQL, SPASQL, N3/Turtle and SHACL rule bodies. Promoted 2026-11-30 from
_build/semantic-web-reasoning-3/codehl.py; SQL and SPASQL added (SQL reserved words from inclusion-engine codefmt.py,
'--' and '/* */' comments, single-quoted strings, embedded SPARQL variables, IRIs and prefixed names).
Use: import sys; sys.path.insert(0, '<_build>/_shared'); import codehl; codehl.render(text, 'SQL', caption, run_url);
inject codehl.CSS once into the page's <style> and codehl.JS once before </body>.

    <figure class="codeblock" data-lang="sparql">
      <figcaption class="codeblock-bar"><span class="codeblock-lang">SPARQL</span> ... <button class="codeblock-copy" data-copy>Copy</button></figcaption>
      <pre><code><span class="ln">... <span class="tk-k">SELECT</span> ...</span></code></pre>
    </figure>

Token classes follow the shared formatter (inclusion-engine codefmt.py): tk-k keyword, tk-s string, tk-c comment,
tk-n number, tk-i IRI (full or prefixed), tk-v variable, tk-f function. This module adds what that formatter lacks for
these pages: SPARQL/Turtle '#' comments (the commented DEFINE line of each A/B twin), prefixed names and N3 '=>'.
Formatting never changes meaning: only tabs, trailing space and blank runs are tidied. The panel is dark in both
themes with literal colours (Step 151). Line numbers are CSS counters, so they never enter copied text; Copy copies
the exact text shown, which is also the text the Run link encodes. The same tokenizer runs in the browser (JS below)
for the SPARQL Workbench sample blocks and as a synchronized highlight layer behind its editable textarea.
Where the rdf-infographic-skill generator already colors the Workbench (pre.sparql-code holding .code-line/tok-* spans,
and its #sparqlHighlight editor layer), the JS leaves those alone and only the Copy behaviour applies (fixed 2026-12-03:
re-reading a colored sample's textContent folded its line numbers into the code and stacked two editor layers)."""
import html
import re
import textwrap

KW = set("""SELECT CONSTRUCT DESCRIBE ASK WHERE FROM NAMED PREFIX BASE DEFINE ORDER GROUP BY HAVING LIMIT OFFSET
DISTINCT REDUCED UNION OPTIONAL MINUS FILTER BIND VALUES AS IN NOT EXISTS GRAPH SERVICE ASC DESC SEPARATOR INSERT
DELETE DATA CLEAR DROP SILENT LOAD WITH USING a""".split())
FN = set("""COUNT SUM MIN MAX AVG SAMPLE GROUP_CONCAT CONCAT REPLACE STR STRSTARTS STRENDS CONTAINS IF COALESCE LANG
LANGMATCHES IRI URI NOW REGEX LCASE UCASE STRLEN SUBSTR ENCODE_FOR_URI BOUND ISIRI ISLITERAL DATATYPE""".split())

TOKEN = re.compile(r"""
 (?P<c>\#[^\n]*)
|(?P<s>\"\"\"[\s\S]*?\"\"\"|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')
|(?P<i><[^<>\s"{}|^`\\]*>)
|(?P<v>[?$][A-Za-z_]\w*)
|(?P<d>@prefix|@base|=>)
|(?P<q>(?:[A-Za-z][\w.-]*)?:[A-Za-z_][\w.-]*(?<!\.)|[A-Za-z][\w-]*:(?=\s))
|(?P<w>[A-Za-z_]\w*)
|(?P<n>\b\d+(?:\.\d+)?\b)
""", re.X)


SQL_KW = set("""SELECT FROM WHERE AND OR NOT IN IS NULL AS ON USING WITH CREATE DROP ALTER TABLE INDEX INSERT INTO
VALUES UPDATE SET DELETE ORDER BY GROUP HAVING LIMIT OFFSET JOIN LEFT RIGHT INNER OUTER UNION ALL DISTINCT CASE WHEN
THEN ELSE END PRIMARY KEY FOREIGN REFERENCES INTEGER INT VARCHAR DECIMAL DATE LONG BIGINT SMALLINT DEFAULT CALL GRANT
REVOKE TO COMMIT ROLLBACK DECLARE BEGIN RETURN EXISTS BETWEEN LIKE ASC DESC SPARQL DEFINE PREFIX BASE GRAPH OPTIONAL
FILTER BIND CONSTRUCT DESCRIBE ASK QUAD STORAGE MAP IRI CLASS""".split())
SQL_FN = FN | set("CAST ROUND UPPER LOWER LENGTH TRIM SUBSTRING NOW".split())
# SQL and SPASQL: '--' and '/* */' comments; '#' is not a comment (it appears inside IRIs and graph names).
TOKEN_SQL = re.compile(r"""
 (?P<c>--[^\n]*|/\*[\s\S]*?\*/)
|(?P<s>'(?:[^'\\]|''|\\.)*'|"(?:[^"\\\n]|\\.)*")
|(?P<i><[^<>\s"{}|^`\\]*>)
|(?P<v>[?$][A-Za-z_]\w*)
|(?P<q>(?:[A-Za-z][\w-]*)?:[A-Za-z_][\w.-]*(?<!\.)|[A-Za-z][\w-]*:(?=\s))
|(?P<w>[A-Za-z_]\w*)
|(?P<n>\b\d+(?:\.\d+)?\b)
""", re.X)
SQL_LANGS = ("sql", "spasql")


def tidy(code):
    lines = [ln.rstrip() for ln in code.replace("\t", "  ").splitlines()]
    return re.sub(r"\n{3,}", "\n\n", textwrap.dedent("\n".join(lines)).strip("\n"))


def _span(cls, text):
    return '<span class="tk-%s">%s</span>' % (cls, html.escape(text, quote=False))


def highlight(code, lang="sparql"):
    sql = lang.lower().split()[0] in SQL_LANGS
    tokre, kw, fn = (TOKEN_SQL, SQL_KW | (KW - {"a"}), SQL_FN) if sql else (TOKEN, KW, FN)
    out, pos = [], 0
    for m in tokre.finditer(code):
        out.append(html.escape(code[pos:m.start()], quote=False))
        kind, tok = m.lastgroup, m.group(0)
        if kind == "w":
            after = code[m.end():m.end() + 1]
            before = code[m.start() - 1:m.start()] if m.start() else ""
            if before != "." and (tok in kw or (tok.upper() in kw and tok.isupper())):
                out.append(_span("k", tok))
            elif tok.upper() in fn and after == "(":
                out.append(_span("f", tok))
            else:
                out.append(html.escape(tok, quote=False))
        else:
            out.append(_span({"d": "k", "q": "i"}.get(kind, kind), tok))
        pos = m.end()
    out.append(html.escape(code[pos:], quote=False))
    return "".join('<span class="ln">%s</span>' % (ln or " ") for ln in "".join(out).split("\n"))


def render(code, lang, caption="", run_url=None):
    """One standard code block. lang: SPARQL, SQL, SPASQL, N3, SHACL (first word decides the tokenizer)."""
    code = tidy(code)
    n = code.count("\n") + 1
    run = ('<a class="codeblock-run" href="%s" target="_blank" rel="noopener noreferrer">Run &#9656;</a>' % html.escape(run_url)) if run_url else ""
    return ('<figure class="codeblock" data-lang="%s"><figcaption class="codeblock-bar"><span class="codeblock-lang">%s</span>'
            '<span class="codeblock-cap">%s</span><span class="codeblock-lines">%d line%s</span>%s'
            '<button type="button" class="codeblock-copy" data-copy="true" aria-label="Copy %s code">Copy</button></figcaption>'
            '<pre><code>%s</code></pre></figure>'
            % (lang.lower().split()[0], html.escape(lang), html.escape(caption), n, "" if n == 1 else "s", run,
               html.escape(lang), highlight(code, lang)))


# Dark panel in both themes: literal colours, never theme variables (fixed-background colour pinning, Step 151).
CSS = """
.codeblock{margin:12px 0;border-radius:12px;overflow:hidden;background:#0c1524;border:1px solid #1b2a42;box-shadow:0 1px 0 rgba(255,255,255,.03) inset,0 6px 18px rgba(4,12,28,.18)}
.codeblock-bar{display:flex;align-items:center;gap:10px;min-height:38px;padding:6px 8px 6px 14px;background:#111d33;border-bottom:1px solid #1b2a42;font:600 .72rem/1.2 Inter,system-ui,sans-serif}
.codeblock-lang{color:#0c1524;background:#7cc8ff;border-radius:5px;padding:3px 7px;letter-spacing:.05em}
.codeblock[data-lang="n3"] .codeblock-lang{background:#c9a7ff}.codeblock[data-lang="shacl"] .codeblock-lang{background:#7fe0b8}
.codeblock[data-lang="sql"] .codeblock-lang{background:#ffd479}.codeblock[data-lang="spasql"] .codeblock-lang{background:#ffad73}
.codeblock-cap{color:#b8c7dd;font-weight:500;flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.codeblock-lines{color:#7389a8;font-weight:500;white-space:nowrap}
.codeblock-copy,.codeblock-run{font:600 .72rem/1 Inter,system-ui,sans-serif;min-height:30px;display:inline-flex;align-items:center;padding:0 11px;border-radius:7px;cursor:pointer;text-decoration:none;white-space:nowrap}
.codeblock-copy{color:#d9e7fb;background:#1b2b48;border:1px solid #2b4169}
.codeblock-run{color:#062033;background:#7cc8ff;border:1px solid #7cc8ff}
.codeblock-copy:hover{background:#24395f}.codeblock-run:hover{background:#a6dbff}
.codeblock-copy:focus-visible,.codeblock-run:focus-visible{outline:2px solid #ffd479;outline-offset:2px}
.codeblock pre{margin:0;padding:14px 16px 14px 0;background:#0c1524!important;color:#dbe6f5!important;border:0!important;border-radius:0!important;
  font:400 .8rem/1.65 "JetBrains Mono",ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;white-space:pre;overflow-x:auto;tab-size:2;counter-reset:ln;max-width:100%}
.codeblock pre code{display:block;min-width:max-content;background:none!important;color:inherit;padding:0;font:inherit;border:0}
.codeblock .ln{display:block;position:relative;padding-left:3.4em}
.codeblock .ln::before{counter-increment:ln;content:counter(ln);position:absolute;left:0;width:2.5em;text-align:right;color:#4a5d7c;user-select:none;-webkit-user-select:none}
.codeblock .ln:hover{background:rgba(124,200,255,.07)}
.tk-k{color:#ff8ac0;font-weight:600}.tk-f{color:#c9a7ff}.tk-v{color:#ffd479}.tk-i{color:#7fe0b8}.tk-s{color:#b9e48f}
.tk-c{color:#8094b2;font-style:italic}.tk-n{color:#ffad73}
@media (max-width:600px){.codeblock pre{font-size:.74rem}.codeblock .ln{padding-left:2.7em}.codeblock .ln::before{width:2em}.codeblock-lines{display:none}}
/* SPARQL Workbench editor: highlighted layer under a transparent textarea */
.hl-editor{position:relative;border-radius:12px;overflow:hidden;background:#0c1524;border:1px solid #1b2a42}
.hl-editor pre,.hl-editor textarea{margin:0;padding:14px 16px 14px 3.4em!important;font:400 .82rem/1.65 "JetBrains Mono",ui-monospace,SFMono-Regular,Menlo,monospace!important;
  white-space:pre!important;overflow:auto;tab-size:2;border:0!important;border-radius:0!important;box-sizing:border-box;width:100%;letter-spacing:0;word-spacing:0}
.hl-editor pre{position:absolute;inset:0;pointer-events:none;background:#0c1524;color:#dbe6f5;counter-reset:ln}
.hl-editor pre .ln{display:block;position:relative;min-height:1.65em}
.hl-editor pre .ln::before{counter-increment:ln;content:counter(ln);position:absolute;left:-3.4em;width:2.5em;text-align:right;color:#4a5d7c}
.hl-editor textarea{position:relative;display:block;min-height:260px;resize:vertical;background:transparent!important;color:transparent!important;caret-color:#ffd479;-webkit-text-fill-color:transparent}
.hl-editor textarea::selection{background:rgba(124,200,255,.3);-webkit-text-fill-color:#dbe6f5}
.hl-editor textarea:focus-visible{outline:2px solid #ffd479;outline-offset:-2px}
@media (forced-colors:active){.hl-editor pre{display:none}.hl-editor textarea{color:CanvasText!important;-webkit-text-fill-color:CanvasText;background:Canvas!important}}
"""

JS = r"""<script>
(function(){
  var KW=new Set('SELECT CONSTRUCT DESCRIBE ASK WHERE FROM NAMED PREFIX BASE DEFINE ORDER GROUP BY HAVING LIMIT OFFSET DISTINCT REDUCED UNION OPTIONAL MINUS FILTER BIND VALUES AS IN NOT EXISTS GRAPH SERVICE ASC DESC SEPARATOR INSERT DELETE DATA CLEAR DROP SILENT LOAD WITH USING a'.split(' '));
  var FN=new Set('COUNT SUM MIN MAX AVG SAMPLE GROUP_CONCAT CONCAT REPLACE STR STRSTARTS STRENDS CONTAINS IF COALESCE LANG LANGMATCHES IRI URI NOW REGEX LCASE UCASE STRLEN SUBSTR ENCODE_FOR_URI BOUND ISIRI ISLITERAL DATATYPE'.split(' '));
  var RE=/(#[^\n]*)|("{3}[\s\S]*?"{3}|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')|(<[^<>\s"{}|^`\\]*>)|([?$][A-Za-z_]\w*)|(@prefix|@base|=>)|((?:[A-Za-z][\w.-]*)?:[A-Za-z_][\w.-]*|[A-Za-z][\w-]*:(?=\s))|([A-Za-z_]\w*)|(\b\d+(?:\.\d+)?\b)/g;
  var CLS=[null,'c','s','i','v','k','i',null,'n'];
  function esc(t){return t.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');}
  function hl(code){
    var out='',pos=0,m;RE.lastIndex=0;
    while((m=RE.exec(code))){
      out+=esc(code.slice(pos,m.index));var tok=m[0],cls=null;
      for(var g=1;g<9;g++){if(m[g]!==undefined){cls=CLS[g];if(g===6&&/\.$/.test(tok)){tok=tok.slice(0,-1);RE.lastIndex--;}
        if(g===7){var after=code.charAt(m.index+tok.length);cls=(KW.has(tok)||(KW.has(tok.toUpperCase())&&tok===tok.toUpperCase()))?'k':(FN.has(tok.toUpperCase())&&after==='('?'f':null);}break;}}
      out+=cls?'<span class="tk-'+cls+'">'+esc(tok)+'</span>':esc(tok);pos=m.index+tok.length;
    }
    out+=esc(code.slice(pos));
    return out.split('\n').map(function(l){return '<span class="ln">'+(l||' ')+'</span>';}).join('');
  }
  window.__codehl=hl;
  function copyText(t,b){var done=function(){b.textContent='Copied';setTimeout(function(){b.textContent='Copy';},1400);};
    if(navigator.clipboard&&navigator.clipboard.writeText){navigator.clipboard.writeText(t).then(done,done);}
    else{var a=document.createElement('textarea');a.value=t;document.body.appendChild(a);a.select();try{document.execCommand('copy');}catch(x){}a.remove();done();}}
  document.addEventListener('click',function(e){var b=e.target.closest('.codeblock-copy');if(!b)return;
    var code=b.closest('.codeblock').querySelector('code');
    copyText(Array.prototype.map.call(code.querySelectorAll('.ln'),function(l){return l.textContent.replace(/\s+$/,'');}).join('\n'),b);});
  function upgradeStatic(){
    document.querySelectorAll('#sparql-explorer pre.sparql-code').forEach(function(pre){
      if(pre.closest('.codeblock'))return;
      if(pre.querySelector('.code-line,[class^="tok-"]'))return; /* already colored by the generator (rdf-infographic-skill tok-* spans): leave it */
      var code=pre.textContent.replace(/\s+$/,'');
      var fig=document.createElement('figure');fig.className='codeblock';fig.setAttribute('data-lang','sparql');
      var n=code.split('\n').length;
      fig.innerHTML='<figcaption class="codeblock-bar"><span class="codeblock-lang">SPARQL</span><span class="codeblock-cap">Workbench sample, companion graph on URIBurner</span><span class="codeblock-lines">'+n+' line'+(n===1?'':'s')+'</span><button type="button" class="codeblock-copy" data-copy="true" aria-label="Copy SPARQL code">Copy</button></figcaption><pre><code>'+hl(code)+'</code></pre>';
      pre.replaceWith(fig);});
  }
  function upgradeEditor(){
    var ta=document.getElementById('sparqlText');if(!ta||ta.closest('.hl-editor'))return;
    if(document.getElementById('sparqlHighlight')||ta.closest('.sparql-editor-shell'))return; /* the generator's own synchronized editor is present */
    var wrap=document.createElement('div');wrap.className='hl-editor';var pre=document.createElement('pre');pre.setAttribute('aria-hidden','true');
    var code=document.createElement('code');pre.appendChild(code);ta.parentNode.insertBefore(wrap,ta);wrap.appendChild(pre);wrap.appendChild(ta);
    ta.setAttribute('spellcheck','false');ta.setAttribute('wrap','off');
    var sync=function(){code.innerHTML=hl(ta.value)+'<span class="ln"> </span>';pre.scrollTop=ta.scrollTop;pre.scrollLeft=ta.scrollLeft;};
    ta.addEventListener('input',sync);ta.addEventListener('scroll',function(){pre.scrollTop=ta.scrollTop;pre.scrollLeft=ta.scrollLeft;});
    var d=Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value');
    Object.defineProperty(ta,'value',{get:function(){return d.get.call(this);},set:function(v){d.set.call(this,v);sync();},configurable:true});
    sync();
  }
  function init(){upgradeStatic();upgradeEditor();}
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();
</script>"""
