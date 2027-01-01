import 'dart:math';

import 'engine.dart';
import 'rule.dart';
import 'sensor_games.dart';
import 'vision_game.dart';

GameEngine createEngine(Rule rule, GameOutput out,
        {required VisionJudge judge, Random? random}) =>
    switch (rule.type) {
      GameType.shakeCount => ShakeCountEngine(rule, out, random: random),
      GameType.bombPass => BombPassEngine(rule, out, random: random),
      GameType.freeze => FreezeEngine(rule, out, random: random),
      GameType.spinTop => SpinTopEngine(rule, out, random: random),
      GameType.eggDelivery => EggDeliveryEngine(rule, out, random: random),
      GameType.targetRoll ||
      GameType.curling ||
      GameType.colorCall ||
      GameType.bingo ||
      GameType.goal =>
        VisionGameEngine(rule, out, judge, random: random),
    };
