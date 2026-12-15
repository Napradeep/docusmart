part of 'home_bloc.dart';

enum HomeStatus { initial, loading, success, failure }

final class HomeState extends Equatable {
  const HomeState({
    this.status = HomeStatus.initial,
    this.dashboard,
    this.failure,
  });

  final HomeStatus status;
  final HomeDashboard? dashboard;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, dashboard, failure];
}
