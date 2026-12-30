# frozen_string_literal: true

# まとめると、音の種類と、区別できなくなる語がどれだけ変わるかを数える。
# 使い方: ruby count.rb まとめ方...
require_relative "lib/merges"
require_relative "lib/phones"

rows = File.readlines("data/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }
seqs = rows.map { Phones.encode(_1[1]).map(&:first).reject { |s| s == "<sp>" } }
words = rows.flat_map { _1[3].to_s.split(" ") }.uniq.select { Phones.moras(_1).size >= 2 }
map = lambda do |seq, rules|
  seq.each_with_index.map { |s, i| (rules.find { |a, n, *| a == s && (n.nil? || n == seq[i + 1]) } || [nil, nil, s])[2] }
end
puts "まとめ方\t音の種類\t前後 1 つずつの組\t区別できなくなる語 (全 #{words.size} 語、アクセントは無視)\t例"
ARGV.each do |name|
  rules, blind = Merges::SETS.fetch(name)
  mapped = seqs.map { map.(_1, rules) }
  tri = mapped.flat_map { |s| s.each_cons(3).map { |a, b, c| blind.key?(b) ? [nil, b, nil] : [a, b, c] } }.uniq.size
  same = words.group_by { |w| map.(Phones.moras(w).flatten, rules) }.values.select { _1.size > 1 }
  lost = same.select { |g| g.map { Phones.moras(_1).flatten }.uniq.size > 1 }
  puts [name, mapped.flatten.uniq.size, tri, lost.sum(&:size), lost.first(4).map { _1.first(3).join("=") }.join("、")].join("\t")
end
