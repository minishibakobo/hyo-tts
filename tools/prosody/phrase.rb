# 抑揚の別の持ち方を比べた試しのコード。使い方: bundle exec ruby tools/prosody/phrase.rb data/units-base.bin
require_relative "../../lib/voice"
SF=Numo::SFloat;S=12/Math.log(2)
l=Marshal.load(File.binread(ARGV[0])).shuffle(random:Random.new(1)); held=l.pop(l.size/10)
nw=Voice::W rescue nw=Bands::CV+Bands::CN
VOW=%w[a i u e o N].map{Phones::ID[_1]}
# 聞こえる重み: 長さ x 声の成分の大きさの 0.6 乗
aud=->(u){ b=u[2].unpack("f*"); k=b.size/nw; g=(0...k).map{b[_1*nw]/Math.sqrt(Bands::NV)}.max; u[1]*Math.exp(0.6*g)*(u[3][3]>0.5 ? 1 : 0)}
l=l.map{|us| us.reject{_1[1].zero?}.map{|u| [u,aud.(u)]}}; held=held.map{|us| us.reject{_1[1].zero?}.map{|u| [u,aud.(u)]}}
m=l.flatten(1).sum(&:last)/l.sum(&:size); [l,held].each{|z| z.each{|us| us.each{_1[1]/=m}}}
q=Voice::Q_PITCH
ev=->(nm,&blk){ e=w=0.0; ab=[]; held.each{|us| p=blk.(us.map(&:first)); us.each_with_index{|(u,a),i| next if a.zero?; 3.times{|j| c=(j==1 ? 1.0 : 0.5)*a; d=(p[i][j]-u[3][j])*S; e+=c*d*d;w+=c; ab<<[d.abs,c]}}}
 ab.sort_by!(&:first); t=ab.sum(&:last); z=0; med=ab.find{(z+=_1[1])>=t/2}[0]; z=0; p9=ab.find{(z+=_1[1])>=t*0.9}[0]
 puts format("%-12s %-34s 聞こえる所のずれ %.2f 半分は%.2f以内 1割は%.2f以上",File.basename(ARGV[0]),nm,Math.sqrt(e/w),med,p9)}
join=->(p){ (0...p.size-1).each{|i| p[i][2]=p[i+1][0]=(p[i][2]+p[i+1][0])/2}; p}
# 句に分ける: from(欄10)が 0 に戻る所
cut=->(us){ g=[]; us.each_with_index{|u,i| (i.zero?||u[0][10]<us[i-1][0][10]||u[0][10]==0) ? g<<[i] : g[-1]<<i}; g}
# 句ごとの特徴: 長さ,核の位置,前の句と次の句の長さ・核,休みから何句目,休みまで何句,文頭から,文末まで,疑問,全体の長さ
pf=->(us){ g=cut.(us); len=g.map{|ix| [ix.size,20].min}; core=g.map{|ix| (ix.index{us[_1][0][5]==3 && us[_1][0][7]!=3}||-1)+1}; n=g.size
 pau=g.map{|ix| us[ix[0]][0][12]==0 ? 1:0}; fr=[];g.each_index{|k| fr<<(pau[k]==1||k==0 ? 0 : fr[-1]+1)}; to=Array.new(n,0);(n-2).downto(0){|k| to[k]=pau[k+1]==1 ? 0 : to[k+1]+1}
 ph=g.map{|ix| us[ix[0]][0][2]}
 g.each_index.map{|k| at=->(a,j,z=0){j.between?(0,n-1) ? a[j] : z}; [0,0,ph[k],0,0,len[k],core[k],at.(len,k-1),at.(core,k-1),at.(len,k+1),at.(core,k+1),fr[k],to[k],[k,15].min,[n-1-k,15].min,us[0][0][16],[us.size/6,31].min]}}
Q2=(5..16).flat_map{|s| (0..30).map{[s,_1]}}
data=l.map{|z| us=z.map(&:first); [us,z.map(&:last),cut.(us),pf.(us)]}
hd=held.map{|z| us=z.map(&:first); [us,cut.(us),pf.(us)]}
flat=data.flat_map{|us,ws,g,f| us.zip(ws)}
keep=flat.each_index.select{flat[_1][1]>0}; X=keep.map{flat[_1][0][0]}; WW=SF[*keep.map{flat[_1][1]}]; ALL=flat.map{_1[0][0]}
fx=data.flat_map{_1[3]}
o_of=->(pr){ # 句ごとの残り
 i=0; y=[];w=[]; data.each{|us,ws,g,_| g.each{|ix| s=ix.sum{ws[_1]}; w<<s+1e-6; y<<[s<=0 ? 0.0 : ix.sum{|k| ws[k]*(0..2).sum{|j| us[k][3][j]-pr[i+k][j]}/3}/s]}; i+=us.size}; [y,w]}
spread=->(t2,m){ v=fx.map{t2.find(_1,m).mean[0]}; j=-1; data.flat_map{|us,_,g,_| g.flat_map{|ix| j+=1; [v[j]]*ix.size}}}
[[80,20],[80,50],[250,30],[250,50]].each{|n,m| fork{
 o=Array.new(flat.size,0.0); t=t2=nil
 3.times{|r|
  t=Tree.new(SF[*keep.map{|i| (0..2).map{flat[i][0][3][_1]-o[i]}}],WW,X,q,max_leaves:n)
  pr=ALL.map{t.find(_1,n).mean.to_a}; y,w=o_of.(pr); t2=Tree.new(SF[*y],SF[*w],fx,Q2,max_leaves:m); o=spread.(t2,m)
  si=-1; ev.("#{r+1}回め 音#{n}葉+句#{m}葉"){|us| si+=1; _,g,f=hd[si]; p=us.map{t.find(_1[0],n).mean.to_a}; g.each_with_index{|ix,k| d=t2.find(f[k],m).mean[0]; ix.each{|i| 3.times{|j| p[i][j]+=d}}}; join.(p)}}
 File.binwrite("cache/phrase-#{File.basename(ARGV[0],".bin")}-#{n}-#{m}.m",Marshal.dump([t,t2]))}}
Process.waitall
