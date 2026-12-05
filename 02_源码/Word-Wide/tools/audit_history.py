"""Read local Git evidence without treating commit timestamps as work hours."""
from pathlib import Path
import argparse, collections, json, re, subprocess

def collect(root, ref):
 def git(*args):
  return subprocess.check_output(['git', '-c', 'core.quotepath=false', '-C', str(root), *args], text=True, encoding='utf-8', errors='replace')
 history=[];churn=collections.Counter();touches=collections.Counter()
 for line in git('log', '--reverse', '--format=%H\t%aI\t%cI\t%s', ref).splitlines():
  sha, authored, committed, subject=line.split('\t',3)
  files=[]
  for row in git('show','--format=','--numstat','--no-renames',sha).splitlines():
   parts=row.split('\t')
   if len(parts)!=3: continue
   added,deleted,name=parts
   a=int(added) if added.isdigit() else 0;d=int(deleted) if deleted.isdigit() else 0
   files.append({'path':name,'added':a,'deleted':d,'binary':added=='-'})
   churn[name]+=a+d;touches[name]+=1
  history.append({'sha':sha,'authored':authored,'committed':committed,'subject':subject,'files':files,
                  'dart_churn':sum(f['added']+f['deleted'] for f in files if f['path'].startswith('lib/') and f['path'].endswith('.dart'))})
 current=[]
 for path in (root/'lib').rglob('*.dart'):
  text=path.read_text(encoding='utf-8')
  current.append({'path':path.relative_to(root).as_posix(),'lines':len(text.splitlines()),'service_references':text.count('AppServices.'),'direct_db_markers':text.count('AppServices.db')})
 return {'history_ref':git('rev-parse',ref).strip(),'commits':len(history),'merge_commits':int(git('rev-list','--count','--merges',ref)),
         'limitations':'Local commits only; no PR/review/CI data or coding-hour inference. Current file metrics describe the working tree, not a historical checkout.',
         'history':history,'working_tree_metrics':current,
         'hotspots':[{'path':name,'churn':count,'touches':touches[name]} for name,count in churn.most_common()]}

def main():
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[1])
 parser.add_argument('--ref',default='HEAD')
 parser.add_argument('--output',type=Path)
 args=parser.parse_args();result=collect(args.root.resolve(),args.ref)
 if args.output:
  args.output.parent.mkdir(parents=True,exist_ok=True)
  args.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 print('Local commits:',result['commits'],'merges:',result['merge_commits'])
 print(result['limitations'])
 for row in sorted(result['working_tree_metrics'],key=lambda x:x['lines'],reverse=True)[:5]:
  print(row['path'],row['lines'],'lines')
if __name__=='__main__': main()
