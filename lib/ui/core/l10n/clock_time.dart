import 'arabic_digits.dart';

/// [time] as the player's clock writes it, in Arabic-Indic digits: minutes
/// and two-digit seconds, as the Screens2 player's «٠:٣١», with the hours
/// before them from the first hour.
String clockTime(Duration time) {
  final seconds = time.inSeconds;
  final hours = seconds ~/ Duration.secondsPerHour;
  final minutes =
      seconds ~/ Duration.secondsPerMinute % Duration.minutesPerHour;
  String twoDigits(int n) => arabicDigits(n).padLeft(2, arabicDigits(0));
  final secondsPart = twoDigits(seconds % Duration.secondsPerMinute);
  return hours > 0
      ? '${arabicDigits(hours)}:${twoDigits(minutes)}:$secondsPart'
      : '${arabicDigits(minutes)}:$secondsPart';
}
