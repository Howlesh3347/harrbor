#ifndef RUNNER_GIGAPIXEL_H_
#define RUNNER_GIGAPIXEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

// Works Topaz Gigapixel through the names Windows gives its buttons, the way a
// screen reader does: no mouse, no keyboard, and it may stay minimised.
//
// This side only looks, presses and opens. What to press is decided in
// app/lib/services/gigapixel.dart.
class Gigapixel {
 public:
  // Answers are given on the thread of |window|, which passes kDone on.
  static constexpr UINT kDone = WM_APP + 2;

  Gigapixel(HWND window, flutter::BinaryMessenger* messenger);
  ~Gigapixel();

  void GiveAnswers();

 private:
  using Value = flutter::EncodableValue;
  using Result = flutter::MethodResult<Value>;

  void Work();
  void Later(std::function<Value()> work, std::unique_ptr<Result> result);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;

  std::mutex lock_;
  std::condition_variable more_;
  bool ending_ = false;
  std::deque<std::pair<std::function<Value()>, std::unique_ptr<Result>>> todo_;
  std::deque<std::pair<Value, std::unique_ptr<Result>>> done_;
  std::thread thread_;
};

#endif  // RUNNER_GIGAPIXEL_H_
