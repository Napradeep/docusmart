part of 'home_bloc.dart';

sealed class HomeEvent extends Equatable {
  const HomeEvent();

  @override
  List<Object?> get props => [];
}

/// First load, or retry after an error. Also starts watching for changes.
final class HomeLoadRequested extends HomeEvent {
  const HomeLoadRequested();
}

/// Pull-to-refresh: keeps the current content visible while loading.
final class HomeRefreshRequested extends HomeEvent {
  const HomeRefreshRequested({this.onDone});

  /// Called when the refresh finished (successfully or not). Lets the
  /// pull-to-refresh indicator stop even if the state did not change.
  final void Function()? onDone;
}

/// The library changed somewhere in the app.
final class _HomeLibraryChanged extends HomeEvent {
  const _HomeLibraryChanged();
}
