import 'package:flutter/material.dart';

/// Shared observer so screens (e.g. Camera) can pause hardware when covered.
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();
