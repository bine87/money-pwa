// 가계부 전반에서 쓰는 수입/지출 색상.
// 화면이 뜨지 않도록 채도를 낮춘 차분한 톤을 사용한다.

import 'package:flutter/material.dart';

/// 수입(녹청)·지출(벽돌빛 빨강) 표시 색상.
class AppColors {
  AppColors._();

  /// 수입 금액에 쓰는 색.
  static const Color income = Colors.teal;

  /// 지출 금액에 쓰는 색. 기본 빨강(F44336)보다 채도를 낮춰 눈에 덜 띄게 한다.
  static const Color expense = Color(0xFFB85C5C);
}
