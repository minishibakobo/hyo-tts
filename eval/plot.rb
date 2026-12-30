# frozen_string_literal: true

# eval/results.tsv から、大きさと誤りの図を描く。使い方: ruby eval/plot.rb  ->  eval/curve.svg
rows = File.readlines("eval/results.tsv", chomp: true, encoding: "UTF-8").drop(1).map { _1.split("\t") }
W, H, L, R, T, B = 900, 560, 70, 50, 84, 60
FONT = %(font-family="Hiragino Sans, Noto Sans JP, WenQuanYi Zen Hei, sans-serif")
x = ->(b) { L + (Math.log(b) - Math.log(450)) / (Math.log(36_000) - Math.log(450)) * (W - L - R) }
y = ->(e) { H - B - e / 22.0 * (H - T - B) }
out = [%(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{W} #{H}" width="#{W}" height="#{H}" #{FONT}><rect width="#{W}" height="#{H}" fill="#ffffff"/>)]
text = ->(px, py, s, size: 13, fill: "#666666", anchor: "start") { out << %(<text x="#{px.round(1)}" y="#{py.round(1)}" font-size="#{size}" fill="#{fill}" text-anchor="#{anchor}">#{s}</text>) }
text.(L, 28, "声のデータの大きさと、音声認識が聞き間違えた音素の割合", size: 17, fill: "#191919")
[0, 5, 10, 15, 20].each { |e| out << %(<line x1="#{L}" x2="#{W - R}" y1="#{y.(e)}" y2="#{y.(e)}" stroke="#e6e6e6"/>); text.(L - 8, y.(e) + 4, "#{e}%", anchor: "end") }
[500, 1_000, 2_000, 5_000, 10_000, 30_000].each { |b| text.(x.(b), H - B + 22, b.to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,'), anchor: "middle") }
text.(W - R, H - 14, "声のデータ (バイト、左ほど小さい。対数目盛り)", anchor: "end")
out << %(<line x1="#{L}" x2="#{W - R}" y1="#{y.(5.3)}" y2="#{y.(5.3)}" stroke="#191919" stroke-dasharray="5 4"/>)
text.(W - R, y.(5.3) - 7, "聞き取れる下限 5.3%", fill: "#191919", anchor: "end")
colors = { "now" => ["#257de0", "この表 (今、合成の声)"], "clean" => ["#257de0", "この表 (今、東北大の声)", true], "first" => ["#f47230", "この表 (最初の形)"], "awa" => ["#00b894", "awa-tts (ニューラルネット)"] }
at = L
dot = ->(cx, cy, c, hollow) { out << (hollow ? %(<circle cx="#{cx.round(1)}" cy="#{cy.round(1)}" r="4.5" fill="#ffffff" stroke="#{c}" stroke-width="2.5"/>) : %(<circle cx="#{cx.round(1)}" cy="#{cy.round(1)}" r="5" fill="#{c}" stroke="#ffffff" stroke-width="2"/>)) }
colors.each { |_, (c, n, h)| dot.(at + 6, 52, c, h); text.(at + 17, 56, n, fill: "#191919"); at += 34 + n.chars.sum { |ch| ch.ascii_only? ? 7 : 13 } }
colors.each do |k, (c, _, hollow)|
  ps = rows.select { _1[0] == k }.map { |_, _, b, e, label| [x.(b.to_f), y.(e.to_f), label, b, e] }.sort_by(&:first)
  out << %(<polyline points="#{ps.map { |a, b| "#{a.round(1)},#{b.round(1)}" }.join(" ")}" fill="none" stroke="#{c}" stroke-width="2"#{%( stroke-dasharray="4 4") if hollow}/>)
  ps.each do |a, b, label, bytes, e|
    dot.(a, b, c, hollow)
    next if label.to_s.empty?
    dx, dy = label.split(",").map(&:to_f)
    text.(a + dx, b + dy, "#{bytes.gsub(/(\d)(?=(\d{3})+$)/, '\1,')} B、#{e}%", size: 12, fill: "#191919", anchor: dx.negative? ? "end" : dx.zero? ? "middle" : "start")
  end
end
File.write("eval/curve.svg", (out << "</svg>").join("\n") + "\n")
