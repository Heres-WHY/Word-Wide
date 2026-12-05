import 'package:flutter/foundation.dart';

final articleDataChanges = ValueNotifier<int>(0);
void articlesChanged() {
  articleDataChanges.value++;
}
