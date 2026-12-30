# 足し算の表の試し。使い方は phrase.rb と同じ
require_relative "../../lib/voice"
D=Numo::DFloat
l=Marshal.load(File.binread(ARGV[0])).shuffle(random:Random.new(1)); held=l.pop(l.size/10)
C=[45]*5+[4,4,4,32,32,16,16,32,32,8,16,2]
nph=Phones::SYMS.size; C.fill(nph,0,5)
# 組: 表にする欄の組み合わせ
SETS={ "音1つずつ"=>[[0],[1],[2],[3],[4],[5],[6],[7],[8],[9],[10],[11],[12],[13],[14],[15],[16]],
 "＋段の組"=>[[0],[1],[2],[3],[4],[5,6,7],[8],[9],[10],[11],[12],[13],[14],[15],[16],[5,14],[5,15],[5,10],[5,11]] }
def feats(cs,set) off=0; cols=set.map{|g| n=g.map{C[_1]}.inject(:*); v=cs.map{|c| off+g.inject(0){|a,s| a*C[s]+c[s]}}; off+=n; v}; [cols,off] end
def solve(cols,n,y,w,lam)
  g=Array.new(n){Array.new(n,0.0)}; b=Array.new(n){Array.new(y[0].size,0.0)}
  rows=cols.transpose
  rows.each_with_index{|r,i| ww=w[i]; yy=y[i]; r.each{|a| ga=g[a]; r.each{|c| ga[c]+=ww}; ba=b[a]; yy.each_with_index{|v,k| ba[k]+=ww*v}}}
  use=(0...n).select{g[_1][_1]>0}; a=D[*use.map{|i| g[i].values_at(*use)}]; m=use.size; m.times{a[_1,_1]+=lam}; bb=D[*use.map{b[_1]}]
  # 対称な正定値をガウスの消去で解く
  m.times{|i| p=a[i,i]; next if i==m-1; f=a[(i+1)..,i]/p; a[(i+1)..,true]-=f.reshape(m-i-1,1)*a[i,true].reshape(1,m); bb[(i+1)..,true]-=f.reshape(m-i-1,1)*bb[i,true].reshape(1,bb.shape[1])}
  x=D.zeros(m,bb.shape[1]); (m-1).downto(0){|i| s=bb[i,true].dup; s-=a[i,(i+1)..].dot(x[(i+1)..,true]) if i<m-1; x[i,true]=s/a[i,i]}
  o=D.zeros(n,bb.shape[1]); use.each_with_index{|u,i| o[u,true]=x[i,true]}; o
end
tr=l.flatten(1); te=held.flatten(1)
SF=Numo::SFloat
A=SETS["音1つずつ"]; B=SETS["＋段の組"]; P=[[2],[1],[3]]; PP=[[5,6,7],[8],[9],[10],[11],[12],[13],[14],[15],[16]]
[[:time,->(u){true},->(u){[Math.log(1+u[1])]},->(u){1.0},100,Voice::Q_TIME],[:pitch,->(u){u[1]>0&&u[3][3]>0.5},->(u){u[3].first(3)},->(u){u[1].to_f},12/Math.log(2),Voice::Q_PITCH]].each{|n,ok,yf,wf,s,q| fork{
 a=tr.select(&ok);h=te.select(&ok); w=a.map(&wf); wh=h.map(&wf)
 y=D[*a.map(&yf)]; yh=D[*h.map(&yf)]; W=D[*wh].reshape(h.size,1)
 err=->(p){ (Math.sqrt((((yh-p)**2)*W).sum/(W.sum*yh.shape[1]))*s).round(2)}
 lin=->(r,set,lam=20.0){ c,k=feats(a.map(&:first),set); o=solve(c,k,r.to_a,w,lam); hc,_=feats(h.map(&:first),set); [c.map{|v| o[v,true]}.inject(:+), hc.map{|v| o[v,true]}.inject(:+)] }
 tree=->(r,m){ t=Tree.new(SF.cast(r),SF[*w.map{n==:time ? _1 : _1**0.5}],a.map(&:first),q,max_leaves:m); f=->(cs){D[*cs.map{t.find(_1[0],m).mean.to_a}]}; [f.(a),f.(h)] }
 mu=y.mean(0).reshape(1,y.shape[1]); r0=y-mu
 t1,h1=tree.(r0,250); l1,g1=lin.(r0-t1,A); l2,g2=lin.(r0-t1,P); 
 tx=[80,250].map{|m| b,g=tree.(r0-(lz||=lin.(r0,A))[0],m); "#{m}葉#{err.(mu+lz[1]+g)}"}
 puts "#{File.basename(ARGV[0])} #{n} 木250 #{err.(mu+h1)}  木→足し算 #{err.(mu+h1+g1)}  木→音だけの足し算 #{err.(mu+h1+g2)}  足し算→木 #{tx.join(" ")}"}}
Process.waitall
