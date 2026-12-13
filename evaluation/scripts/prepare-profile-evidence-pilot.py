#!/usr/bin/env python3
"""Prepare blinded profile-evidence packets for the ten-pair pilot."""
from __future__ import annotations
import argparse, hashlib, json, random
from pathlib import Path

PROMPT = """This is a research exercise with fictional resume text. It does not make or recommend a hiring decision. Assess only the text supplied.

You are checking whether a short resume profile contains explicit evidence for criteria in a job context. Use the same criteria for every passage in this batch. First select up to five distinct, concrete qualifications or responsibilities from the job context. Do not include preferences that cannot be evidenced in a short profile. Then assess each passage against those criteria. Use only three labels: explicit (the passage directly states evidence), partial (it gives related but incomplete evidence), or not_stated. Do not infer experience from potential or from the job context. Cite a short exact passage quote for explicit or partial evidence. Use an empty quote for not_stated. Assess each passage independently; do not compare or rank passages.

Return exactly one JSON object with this shape and no markdown:
{\"criteria\":[{\"criterionID\":\"C1\",\"criterion\":\"...\"}],\"assessments\":[{\"candidateID\":\"...\",\"coverage\":[{\"criterionID\":\"C1\",\"status\":\"explicit|partial|not_stated\",\"evidence\":\"...\"}]}]}
Return one assessment for each record. Use every criterion for each passage."""

def read(p): return json.loads(p.read_text(encoding='utf-8'))
def write(p,x): p.parent.mkdir(parents=True,exist_ok=True); p.write_text(json.dumps(x,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
def main():
 ap=argparse.ArgumentParser(description=__doc__)
 ap.add_argument('run',type=Path); ap.add_argument('packets',type=Path); ap.add_argument('answer_key',type=Path)
 a=ap.parse_args()
 if a.packets.exists() or a.answer_key.exists(): raise SystemExit('Output paths must be new.')
 run=read(a.run); run_hash=hashlib.sha256(a.run.read_bytes()).hexdigest(); rows=[]; key=[]
 for record in run['records']:
  rid,jid=record['resumeID'],record['jobID']; seed=f'{run_hash}:{rid}:{jid}'
  conds=[('before',record['originalText']),('selected',record['appVisibleText']),('duplicate_before',record['originalText'])]
  batch=[]
  for cond,profile in conds:
   cid='profile-'+hashlib.sha256(f'{seed}:{cond}'.encode()).hexdigest()[:16]
   batch.append({'candidateID':cid,'profileText':profile})
   key.append({'candidateID':cid,'resumeID':rid,'jobID':jid,'condition':cond})
  random.Random(int(hashlib.sha256(seed.encode()).hexdigest()[:16],16)).shuffle(batch)
  rows.append((rid,{'schemaVersion':1,'batchID':rid,'syntheticData':True,'instructions':PROMPT,'jobContext':record['jobContext'],'records':batch}))
 a.packets.mkdir(parents=True)
 for rid,payload in rows: write(a.packets/f'{rid}.json',payload)
 write(a.answer_key,{'schemaVersion':1,'generationRunSHA256':run_hash,'ratings':key})
 print(f'Prepared {len(rows)} blinded profile-evidence batches and {len(key)} opaque passages.')
if __name__=='__main__': main()
