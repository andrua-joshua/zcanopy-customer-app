import 'package:video_player/video_player.dart';

VideoPlayerController localVideoController(String path) {
  return VideoPlayerController.networkUrl(Uri.parse(path));
}
