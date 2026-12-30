#include "mrubyc.h"

/* MioTTS.new(voice) voice は :nn か :hyo。省けば、入っている声のうち先の方 */
static void
c_miotts_new(mrbc_vm *vm, mrbc_value v[], int argc)
{
  const char *name = NULL;
  if (1 <= argc) {
    if (v[1].tt != MRBC_TT_SYMBOL) {
      mrbc_raise(vm, MRBC_CLASS(TypeError), "voice must be a Symbol");
      return;
    }
    name = mrbc_symbol_cstr(&v[1]);
  }
  int voice = miotts_voice(name);
  if (voice == MIOTTS_NONE) {
    mrbc_raise(vm, MRBC_CLASS(ArgumentError), MIOTTS_UNKNOWN_VOICE);
    return;
  }
  mrbc_value self = mrbc_instance_new(vm, v->cls, miotts_size(voice));
  miotts_open((miotts *)self.instance->data, voice);
  SET_RETURN(self);
}

/* say(kana) -> Integer */
static void
c_miotts_say(mrbc_vm *vm, mrbc_value v[], int argc)
{
  if (argc != 1 || v[1].tt != MRBC_TT_STRING) {
    mrbc_raise(vm, MRBC_CLASS(TypeError), "kana must be a String");
    return;
  }
  miotts *tts = (miotts *)v->instance->data;
  int32_t total = tts->say(tts->work, (const char *)GET_STRING_ARG(1));
  if (total < 0) {
    mrbc_raise(vm, MRBC_CLASS(ArgumentError), MIOTTS_WHY(total));
    return;
  }
  SET_INT_RETURN(total);
}

/* read(count = 256) -> String | nil */
static void
c_miotts_read(mrbc_vm *vm, mrbc_value v[], int argc)
{
  mrbc_int_t count = 256;
  if (1 <= argc) {
    if (v[1].tt != MRBC_TT_INTEGER) {
      mrbc_raise(vm, MRBC_CLASS(TypeError), "count must be an Integer");
      return;
    }
    count = GET_INT_ARG(1);
  }
  if (count < 1 || 16384 < count) {
    mrbc_raise(vm, MRBC_CLASS(ArgumentError), MIOTTS_BAD_COUNT);
    return;
  }
  miotts *tts = (miotts *)v->instance->data;
  mrbc_value pcm = mrbc_string_new(vm, NULL, count * 2);
  int size = miotts_read(tts, pcm.string->data, (int)count);
  if (size == 0) {
    mrbc_decref(&pcm);
    SET_NIL_RETURN();
    return;
  }
  pcm.string->size = size;
  pcm.string->data[size] = '\0';
  SET_RETURN(pcm);
}

/* rate -> Integer */
static void
c_miotts_rate(mrbc_vm *vm, mrbc_value v[], int argc)
{
  SET_INT_RETURN(((miotts *)v->instance->data)->rate);
}

void
mrbc_miotts_init(mrbc_vm *vm)
{
  mrbc_class *class_MioTTS = mrbc_define_class(vm, "MioTTS", mrbc_class_object);

  mrbc_define_method(vm, class_MioTTS, "new", c_miotts_new);
  mrbc_define_method(vm, class_MioTTS, "say", c_miotts_say);
  mrbc_define_method(vm, class_MioTTS, "read", c_miotts_read);
  mrbc_define_method(vm, class_MioTTS, "rate", c_miotts_rate);
}
