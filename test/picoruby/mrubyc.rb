# PicoRuby の mruby/c 版 (FemtoRuby) に miotts を入れるビルドの設定。test/mrbgem.rb が使う
MRuby::Build.new("miotts-mrubyc") do |conf|
  conf.toolchain
  conf.cc.defines += %w[PICORB_PLATFORM_POSIX PICORB_INT64 MRBC_TICK_UNIT=4 MRBC_TASK_SCHEDULER_HOOK MRBC_TIMESLICE_TICK_COUNT=3 MRBC_USE_STRING_UTF8 MAX_SYMBOLS_COUNT=2000]
  conf.femtoruby
  conf.linker.libraries += %w[ssl crypto]
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gem core: "picoruby-picotest"
  conf.gem core: "picoruby-metaprog"
  conf.gem core: "picoruby-pack"
  conf.gem File.expand_path("../../mrbgems/picoruby-miotts", __dir__) do |spec|
    spec.cc.defines += ENV["MIOTTS_DEFINES"].to_s.split
  end
end
