# 高さを母音だけに持つ形の試し。使い方は phrase.rb と同じ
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
jobs=[]
jobs<<->{ x=l.flatten(1).select{_1[0][3][3]>0.5}.map(&:first); t=Tree.new(SF[*x.map{_1[3].first(3)}],SF[*x.map{_1[1]**0.5}],x.map(&:first),q,max_leaves:500)
 [250,500].each{|n| ev.("今の形、3点 #{n}葉"){|us| join.(us.map{t.find(_1[0],n).mean.to_a})}}}
jobs<<->{ x=l.flatten(1).select{_1[1]>0}; t=Tree.new(SF[*x.map{_1[0][3].first(3)}],SF[*x.map{_1[1]}],x.map{_1[0][0]},q,max_leaves:500)
 [250,500].each{|n| ev.("聞こえる所に重み、3点 #{n}葉"){|us| join.(us.map{t.find(_1[0],n).mean.to_a})}}}
line=->(us,vals){ at=[0]; us.each{at<<at[-1]+_1[1]}; ks=[]; us.each_with_index{|u,i| next unless vals[i]; v=vals[i]; v.size==1 ? ks<<[(at[i]+at[i+1])/2.0,v[0]] : ks<<[at[i],v[0]]<<[at[i+1],v[1]]}
 f=->(t){ next 0.0 if ks.empty?; j=ks.index{_1[0]>=t}; next ks[-1][1] if j.nil?; next ks[0][1] if j.zero?; a,b=ks[j-1],ks[j]; b[0]==a[0] ? b[1] : a[1]+(b[1]-a[1])*(t-a[0])/(b[0]-a[0])}
 us.each_index.map{|i| [f.(at[i]+0.0),f.((at[i]+at[i+1])/2.0),f.(at[i+1]+0.0)]}}
[[2,[315,630],[0,2]],[1,[430,860],[1]]].each{|c,ns,ix| jobs<<->{ x=l.flatten(1).select{_1[1]>0&&VOW.include?(_1[0][0][2])}; t=Tree.new(SF[*x.map{|u| u[0][3].values_at(*ix)}],SF[*x.map{_1[1]}],x.map{_1[0][0]},q,max_leaves:ns.max)
 ev.("(教師の値を母音#{c}点に間引いただけ)"){|us| line.(us,us.map{VOW.include?(_1[0][2])&&_1[3][3]>0.5 ? _1[3].values_at(*ix) : nil})}
 ns.each{|n| ev.("母音だけに#{c}点 #{n}葉"){|us| line.(us,us.map{VOW.include?(_1[0][2]) ? t.find(_1[0],n).mean.to_a : nil})}}}}
jobs.each{|j| fork(&j)}; Process.waitall
