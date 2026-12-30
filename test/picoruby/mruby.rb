# PicoRuby (mruby) に miotts を入れるビルドの設定。test/mrbgem.rb が使う
MRuby::Build.new("miotts-mruby") do |conf|
  conf.toolchain :gcc
  conf.cc.defines += %w[PICORB_PLATFORM_POSIX MRB_TICK_UNIT=4 MRB_TIMESLICE_TICK_COUNT=3 MRB_INT64 MRB_NO_BOXING MRB_UTF8_STRING]
  conf.picoruby
  conf.linker.libraries += %w[ssl crypto]
  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gem core: "picoruby-bin-picoruby"
  conf.gem core: "picoruby-picotest"
  conf.gem File.expand_path("../../mrbgems/picoruby-miotts", __dir__) do |spec|
    spec.cc.defines += ENV["MIOTTS_DEFINES"].to_s.split
  end
end
