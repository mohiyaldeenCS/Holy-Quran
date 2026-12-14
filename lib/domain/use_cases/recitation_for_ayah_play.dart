import '../models/playback_plan.dart';
import '../models/recitation.dart';

/// The recitation that plays from an ayah of [riwaya] (`AU-03`, D-224): the
/// app's [current] one, else the last [plan]'s, each only while it reads
/// [riwaya], since a plan plays the edition's riwaya alone. Null when
/// neither does, and playing from the ayah is then not offered.
Recitation? recitationForAyahPlay(
  String riwaya, {
  Recitation? current,
  PlaybackPlan? plan,
}) => [
  ?current,
  ?plan?.recitation,
].where((recitation) => recitation.riwaya == riwaya).firstOrNull;
