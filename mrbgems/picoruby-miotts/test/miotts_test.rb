class MioTTSTest < Picotest::Test
  KANA = "キョ'ーワ/イ'イ/テ'ンキデスネ。"

  def test_nn
    tts = MioTTS.new(:nn)
    assert_equal(24000, tts.rate)
    assert_equal(44544, tts.say(KANA))
    assert_equal(44544 * 2, drain(tts))
    assert_equal(nil, tts.read)
  end

  def test_hyo
    tts = MioTTS.new(:hyo)
    assert_equal(16000, tts.rate)
    assert_equal(29888, tts.say(KANA))
    assert_equal(29888 * 2, drain(tts))
    assert_equal(nil, tts.read)
  end

  def test_silent_before_say
    assert_equal(nil, MioTTS.new(:hyo).read)
    assert_equal(nil, MioTTS.new(:nn).read)
  end

  def test_read_count
    tts = MioTTS.new(:hyo)
    tts.say(KANA)
    assert_equal(2, tts.read(1).bytesize)
    assert_equal(512, tts.read.bytesize)
    assert_raise(ArgumentError) { tts.read(0) }
    assert_raise(ArgumentError) { tts.read(16385) }
  end

  def test_say_again_stops_the_last_sentence
    tts = MioTTS.new(:hyo)
    tts.say(KANA)
    tts.read(1000)
    total = tts.say("ア'メ。")
    assert_equal(total * 2, drain(tts))
  end

  def test_bad_arguments
    assert_raise(ArgumentError) { MioTTS.new(:someone) }
    tts = MioTTS.new(:nn)
    assert_raise(ArgumentError) { tts.say("漢字") }
    assert_raise(ArgumentError) { tts.say("") }
    assert_raise(ArgumentError) { tts.say("ア'メ/" * 100) }
  end

  def drain(tts)
    size = 0
    while pcm = tts.read(256)
      size += pcm.bytesize
    end
    size
  end
end
