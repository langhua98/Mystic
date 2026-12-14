import sherpa_onnx, soundfile as sf, numpy as np, json
from lines import LINES
m='/tmp/claude-0/s/033486397692/scratchpad/tts/kokoro-multi-lang-v1_0/'
cfg=sherpa_onnx.OfflineTtsConfig(model=sherpa_onnx.OfflineTtsModelConfig(kokoro=sherpa_onnx.OfflineTtsKokoroModelConfig(
  model=m+'model.onnx',voices=m+'voices.bin',tokens=m+'tokens.txt',data_dir=m+'espeak-ng-data',dict_dir=m+'dict',
  lexicon=m+'lexicon-us-en.txt,'+m+'lexicon-zh.txt'),num_threads=4),
  rule_fsts=m+'phone-zh.fst,'+m+'date-zh.fst,'+m+'number-zh.fst',max_num_sentences=1)
tts=sherpa_onnx.OfflineTts(cfg)
out=[]
for i,(t,txt) in enumerate(LINES):
    a=tts.generate(txt,sid=49,speed=0.82)
    x=np.array(a.samples,dtype=np.float32)
    # trim silence
    nz=np.where(np.abs(x)>0.01)[0]; x=x[max(0,nz[0]-400):nz[-1]+2000]
    sf.write(f'n{i:02d}.wav',x,a.sample_rate)
    out.append((t,round(len(x)/a.sample_rate,2),txt))
    print(i,t,round(len(x)/a.sample_rate,2),t+len(x)/a.sample_rate,txt,a.sample_rate)
json.dump(out,open('durs.json','w'),ensure_ascii=False)
