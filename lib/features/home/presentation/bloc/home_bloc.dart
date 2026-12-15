import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/home_repository.dart';
import '../../domain/home_stats.dart';

part 'home_event.dart';
part 'home_state.dart';

class HomeBloc extends Bloc<HomeEvent, HomeState> {
  HomeBloc(this._repository) : super(const HomeState()) {
    // droppable: a second request while one is running is ignored.
    on<HomeLoadRequested>(_onLoad, transformer: droppable());
    on<HomeRefreshRequested>(_onRefresh, transformer: droppable());
    // restartable: a burst of changes results in one final reload.
    on<_HomeLibraryChanged>(
      (_, emit) => _load(emit),
      transformer: restartable(),
    );
  }

  final HomeRepository _repository;
  StreamSubscription<void>? _changes;

  Future<void> _onLoad(HomeLoadRequested event, Emitter<HomeState> emit) async {
    _changes ??= _repository.watchChanges().listen(
      (_) => add(const _HomeLibraryChanged()),
    );
    emit(const HomeState(status: HomeStatus.loading));
    await _load(emit);
  }

  Future<void> _onRefresh(
    HomeRefreshRequested event,
    Emitter<HomeState> emit,
  ) async {
    try {
      await _load(emit);
    } finally {
      event.onDone?.call();
    }
  }

  Future<void> _load(Emitter<HomeState> emit) async {
    final result = await _repository.loadDashboard();
    switch (result) {
      case Ok(:final value):
        emit(HomeState(status: HomeStatus.success, dashboard: value));
      case Err(:final failure):
        // On a failed reload keep showing the last good content.
        emit(
          state.dashboard != null
              ? HomeState(
                  status: HomeStatus.success,
                  dashboard: state.dashboard,
                  failure: failure,
                )
              : HomeState(status: HomeStatus.failure, failure: failure),
        );
    }
  }

  @override
  Future<void> close() async {
    await _changes?.cancel();
    return super.close();
  }
}
