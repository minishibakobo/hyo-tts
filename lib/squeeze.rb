# frozen_string_literal: true

# 声ファイル (HYO2) を、中身を変えずに算術符号で詰める (HYO3)。元に戻すのは hyo_unpack (unpack.h)。
# 1 ビットごとに「0 になる確率」を持ち、出るたびに直す。よく出る値ほど短くなる。
# 確率は、見方 (何と比べるか) を変えた 2 つか 3 つの表から引き、出た回数の多い表ほど信用して平均する。
class Squeeze
  # 確率の表。初めは半々で、少ない回数のうちは速く、慣れたらゆっくり動かす
  class Odds
    def initialize = @t = Hash.new { |h, k| h[k] = [32_768, 0] }
    def [](key) = @t[key]
    def self.learn(o, bit)
      n = o[1]
      o[0] += bit.zero? ? (65_536 - o[0]) * STEP[n] >> 16 : -(o[0] * STEP[n] >> 16)
      o[0] = o[0].clamp(512, 65_024)
      o[1] = n + 1 if n < STEP.size - 1
    end
    STEP = (0..24).map { |n| (65_536 / (n + 1.6)).round }.freeze
  end

  def initialize
    @odds = Odds.new
    @low, @range, @out, @cost = 0, 0xFFFFFFFF, "".b, Hash.new(0.0)
    @cache, @pending, @first = 0, 0, true
  end
  attr_reader :cost

  # keys: 見方ごとの表の名前。先頭の名前の先頭の語で、内訳 (cost) を数える
  def bit(keys, b)
    os = keys.map { @odds[_1] }
    ws = os.map { _1[1] * 5 + 2 }
    p = os.each_index.sum { os[_1][0] * ws[_1] } / ws.sum
    @cost[keys[0][0]] -= Math.log2((b.zero? ? p : 65_536 - p) / 65_536.0) / 8
    m = (@range >> 16) * p
    if b.zero? then @range = m else @low += m; @range -= m end
    os.each { Odds.learn(_1, b) }
    while @range < 1 << 24
      shift
      @range = @range << 8 & 0xFFFFFFFF
    end
  end

  def shift
    if @low < 0xFF000000 || @low > 0xFFFFFFFF
      carry = @low >> 32
      @out << (@cache + carry & 255) unless @first
      @pending.times { @out << (255 + carry & 255) }
      @pending = 0
      @first = false
      @cache = @low >> 24 & 255
    else
      @pending += 1
    end
    @low = (@low & 0x00FFFFFF) << 8
  end

  def finish
    5.times { shift }
    @out.sub(/\0+\z/n, "")
  end

  def tree(keys, v, n)
    at = 1
    (n - 1).downto(0) { |i| b = v >> i & 1; bit(keys.map { [*_1, at] }, b); at = at << 1 | b }
  end

  # 前の値からのずれ。0 か、向き、大きさを 1 つずつ
  def near(keys, d)
    put = ->(i, b) { bit(keys.map { [*_1, i] }, b) }
    put.(0, d.zero? ? 0 : 1)
    return if d.zero?
    put.(1, d.positive? ? 0 : 1)
    n = d.abs
    (1...n).each { put.(1 + [_1, 9].min, 1) }
    put.(1 + [n, 9].min, 0)
  end

  def self.call(b) = new.call(b)

  def call(b)
    cls, split, rules, blinds, waves, hisses, len, slen, kl, pa, qd = b[4, 11].unpack("C11")
    k, loud, pb, ab, depth = split == 1 ? 1 : kl & 15, kl >> 4, pa >> 4, pa & 15, qd & 15
    sizes = b[15, 6].unpack("v3")
    at = 21
    row = Array.new(56, 0)
    cls.times { |c| now = b[at, 7].unpack1("b*").chars.map(&:to_i); at += 7; now.each_with_index { |v, i| bit([[:mask, i.zero? ? 0 : now[i - 1], row[i]]], v) }; row = now }
    rules.times { b[at, 3].bytes.each_with_index { |v, i| tree([[:rule, i]], v, 8) }; at += 3 }
    blinds.times { b[at, 2].bytes.each { |v| tree([[:rule, 3]], v, 8) }; at += 2 }
    cb = (cls - 1).bit_length
    sizes.each_with_index do |n, t|
      s = b[at, n].unpack1("B*")
      at += n
      i = 0
      get = ->(w) { v = s[i, w].to_i(2); i += w; v }
      last = Array.new(k) { [0, 0, 0, 0] }
      old = [0, 0, 0]
      up = nil
      walk = lambda do |parent, depth_|
        leaf = get.(1)
        bit([[:shape, t, [depth_, 12].min], [:shape, [depth_, 12].min]], leaf)
        if leaf.zero?
          q = get.(11)
          slot, arg = q >> 6, q & 63
          tree([[:slot, t, parent], [:slot]], slot, 5)
          slot < 5 ? tree([[:arg, t], [:arg, :at, slot]], arg, cb) : tree([[:limit, slot], [:limit]], arg, 5)
          walk.(slot, depth_ + 1)
          walk.(slot, depth_ + 1)
        elsif t.zero?
          now = []
          k.times do |j|
            p, a, g, h = get.(pb), get.(ab), get.(loud), get.(loud)
            ref = j.zero? ? last[0] : now[j - 1]
            side = j.zero? ? 0 : 1
            [[g, 2, :loud], [h, 3, :breath]].each do |v, f, name|
              # もう 1 つの見方は、前の葉の同じ区間が今の比べる相手よりどれだけ大きかったか。息は、周期成分の大きさも見る
              views = ->(*k) { [[name, *k], [name, :up, (last[j][f] - ref[f]).clamp(-4, 4), *k]] + (f == 3 ? [[name, :on, g >> 2, *k]] : []) }
              bit(views.(side, :zero, ref[f].zero? ? 0 : 1, f == 3 && g.zero? ? 0 : 1), v.zero? ? 1 : 0)
              next if v.zero?
              ref[f].zero? ? tree(views.(:new), v, loud) : near(views.(side), v - ref[f])
            end
            [[p, g, 0, pb, :wave], [a, h, 1, ab, :hiss]].each do |v, on, f, w, name|
              next if on.zero?
              views = ->(*k) { [[name, *k], [name, :at, j, *k]] }
              c = [ref[f], last[j][f]]
              bit(views.(side, :same), v == c[0] ? 0 : 1)
              next if v == c[0]
              if c[1] != c[0]
                bit(views.(side, :before), v == c[1] ? 0 : 1)
                next if v == c[1]
              end
              tree(views.(:new), v, w)
            end
            # 音の出ない所の番号は書かないので、比べる相手も前のままにする
            now << [g.zero? ? ref[0] : p, h.zero? ? ref[1] : a, g, h]
          end
          last = now
        elsif t == 1
          v = get.(7)
          near([[:time]], v - old[0])
          old[0] = v
        else
          3.times { |j| v = get.(6); r = j.zero? ? old[0] : old[j - 1]; near([[:pitch, j.zero? ? 0 : 1]], v - r); old[j] = v }
        end
      end
      walk.(18, 0)
    end
    s = b[at..].unpack1("B*")
    i = 0
    [[waves.zero? ? 256 : waves, len], [hisses, slen]].each_with_index do |(n, l), t|
      n.times do
        a = c = 0
        l.times do |x|
          v = s[i, depth].to_i(2)
          i += depth
          v -= 1 << depth if v >> depth - 1 == 1
          # 前の 2 標本の続きから見当を付け、ずれだけを書く
          guess = x < 2 ? a : (a * 2 - c).clamp(-(1 << depth - 1), (1 << depth - 1) - 1)
          near([[:sample, t, [x / 3, 5].min], [:sample, :at, t, x], [:sample, :move, t, (a - c).clamp(-3, 3)]], v - guess)
          c, a = a, v
        end
      end
      i = (i + 7) / 8 * 8
    end
    "HYO3".b + b[4, 11] + finish
  end
end
