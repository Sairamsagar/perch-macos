"""Offline structural checks for site paths, app artwork, ZIP and native screenshots."""
import re, struct, zipfile
from pathlib import Path
from xml.etree import ElementTree as ET
from html.parser import HTMLParser

base=Path(__file__).resolve().parents[1]
site=base/'Site'
assets=base/'Assets'
class Document(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids=set()
        self.references=set()
        self.tags=[]
    def handle_starttag(self,tag,attrs):
        attrs=dict(attrs)
        if 'id' in attrs:
            assert attrs['id'] not in self.ids,attrs['id']
            self.ids.add(attrs['id'])
        for key in ('src','href'):
            if key in attrs:self.references.add(attrs[key])
        if tag not in 'img meta br link hr input source'.split():self.tags.append(tag)
    def handle_endtag(self,tag):
        assert self.tags.pop()==tag,tag
def size(f):
    with f.open('rb') as stream:
        head=stream.read(24)
        assert head[:8]==b'\x89PNG\r\n\x1a\n',f
        return struct.unpack('>II',head[16:24])
doc=Document()
doc.feed((site/'index.html').read_text())
assert not doc.tags,doc.tags
for ref in doc.references:
    if ref.startswith('#'):assert ref[1:] in doc.ids,ref
    else:assert (site/ref).is_file(),ref
js=(site/'demo.js').read_text()
for ident in re.findall(r"\$\('#([\w-]+)'\)",js):assert ident in doc.ids,ident
css=(site/'quindeo.css').read_text()
assert css.count('{')==css.count('}')
print('PASS markup structure and',len(doc.references),'offline references')
files=list((assets/'Providers').glob('*.svg'))
assert len(files)==13
with zipfile.ZipFile(site/'Quindeo.zip') as archive:
    assert archive.testzip() is None
    for f in files+[assets/'Quindeo.svg']:
        assert ET.parse(f).getroot().get('viewBox')
        assert f.read_bytes()==(site/'marks'/f.name).read_bytes()
        assert f.read_bytes()==archive.read('Quindeo.app/Contents/Resources/'+str(f.relative_to(base)))
        assert size(base/'Design/Marks-4096'/(f.stem+'.png'))==(4096,4096)
        if f.stem!='Quindeo':assert "'"+f.stem+"'" in js
assert size(base/'Design/Quindeo-4096.png')==(4096,4096)
print('PASS 13 matching vector marks in app and site, plus 15 4096px exports')
for screen,expected in [('14',(1208,992)),('16',(1324,1096))]:
    for preview in ('Peek','Review'):
        assert size(site/'preview'/(screen+'-'+preview+'.png'))==((820,220) if screen=='14' else (872,220))
    for view in ['Next','Providers' ,'Usage','Sessions','Chat','Compact']:
        path=site/'preview'/(screen+'-'+view+'.png')
        assert size(path)==((624,64) if view=='Compact' else expected),(path,size(path))
print('PASS 16 Retina previews at 14-inch and 16-inch sizes')
