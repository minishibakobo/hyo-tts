#include "mruby.h"
#include "mruby/presym.h"
#include "mruby/class.h"
#include "mruby/data.h"
#include "mruby/string.h"

static const struct mrb_data_type mrb_miotts_type = { "MioTTS", mrb_free };

/* MioTTS.new(voice) voice は :nn か :hyo。省けば、入っている声のうち先の方 */
static mrb_value
mrb_miotts_initialize(mrb_state *mrb, mrb_value self)
{
  mrb_sym name = 0;
  mrb_get_args(mrb, "|n", &name);
  int voice = miotts_voice(name ? mrb_sym_name(mrb, name) : NULL);
  if (voice == MIOTTS_NONE) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, MIOTTS_UNKNOWN_VOICE);
  }
  mrb_free(mrb, DATA_PTR(self));
  mrb_data_init(self, NULL, &mrb_miotts_type);
  miotts *tts = (miotts *)mrb_malloc(mrb, miotts_size(voice));
  miotts_open(tts, voice);
  mrb_data_init(self, tts, &mrb_miotts_type);
  return self;
}

/* say(kana) -> Integer */
static mrb_value
mrb_miotts_say(mrb_state *mrb, mrb_value self)
{
  const char *kana;
  mrb_get_args(mrb, "z", &kana);
  miotts *tts = (miotts *)mrb_data_get_ptr(mrb, self, &mrb_miotts_type);
  int32_t total = tts->say(tts->work, kana);
  if (total < 0) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, MIOTTS_WHY(total));
  }
  return mrb_int_value(mrb, total);
}

/* read(count = 256) -> String | nil */
static mrb_value
mrb_miotts_read(mrb_state *mrb, mrb_value self)
{
  mrb_int count = 256;
  mrb_get_args(mrb, "|i", &count);
  if (count < 1 || 16384 < count) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, MIOTTS_BAD_COUNT);
  }
  miotts *tts = (miotts *)mrb_data_get_ptr(mrb, self, &mrb_miotts_type);
  mrb_value pcm = mrb_str_new(mrb, NULL, count * 2);
  int size = miotts_read(tts, (uint8_t *)RSTRING_PTR(pcm), (int)count);
  if (size == 0) {
    return mrb_nil_value();
  }
  return mrb_str_resize(mrb, pcm, size);
}

/* rate -> Integer */
static mrb_value
mrb_miotts_rate(mrb_state *mrb, mrb_value self)
{
  miotts *tts = (miotts *)mrb_data_get_ptr(mrb, self, &mrb_miotts_type);
  return mrb_int_value(mrb, tts->rate);
}

void
mrb_picoruby_miotts_gem_init(mrb_state *mrb)
{
  struct RClass *class_MioTTS = mrb_define_class_id(mrb, MRB_SYM(MioTTS), mrb->object_class);
  MRB_SET_INSTANCE_TT(class_MioTTS, MRB_TT_CDATA);

  mrb_define_method_id(mrb, class_MioTTS, MRB_SYM(initialize), mrb_miotts_initialize, MRB_ARGS_OPT(1));
  mrb_define_method_id(mrb, class_MioTTS, MRB_SYM(say), mrb_miotts_say, MRB_ARGS_REQ(1));
  mrb_define_method_id(mrb, class_MioTTS, MRB_SYM(read), mrb_miotts_read, MRB_ARGS_OPT(1));
  mrb_define_method_id(mrb, class_MioTTS, MRB_SYM(rate), mrb_miotts_rate, MRB_ARGS_NONE());
}

void
mrb_picoruby_miotts_gem_final(mrb_state *mrb)
{
}
