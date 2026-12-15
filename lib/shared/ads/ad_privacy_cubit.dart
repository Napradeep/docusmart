import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/ads/ad_service.dart';

class AdPrivacyState extends Equatable {
  const AdPrivacyState({
    this.optionsRequired = false,
    this.busy = false,
    this.failureCount = 0,
  });

  /// Whether the law requires an entry point to change ad consent here.
  final bool optionsRequired;
  final bool busy;

  /// Goes up each time the privacy form could not be shown, so the screen
  /// can show a message once per failure.
  final int failureCount;

  AdPrivacyState copyWith({
    bool? optionsRequired,
    bool? busy,
    int? failureCount,
  }) {
    return AdPrivacyState(
      optionsRequired: optionsRequired ?? this.optionsRequired,
      busy: busy ?? this.busy,
      failureCount: failureCount ?? this.failureCount,
    );
  }

  @override
  List<Object?> get props => [optionsRequired, busy, failureCount];
}

/// Offers Google's ad privacy form where consent rules require it.
class AdPrivacyCubit extends Cubit<AdPrivacyState> {
  AdPrivacyCubit(this._ads) : super(const AdPrivacyState());

  final AdService _ads;

  Future<void> check() async {
    final required = await _ads.privacyOptionsRequired();
    if (!isClosed) emit(state.copyWith(optionsRequired: required));
  }

  Future<void> openOptions() async {
    if (state.busy) return;
    emit(state.copyWith(busy: true));
    final shown = await _ads.showPrivacyOptions();
    if (isClosed) return;
    emit(
      state.copyWith(
        busy: false,
        failureCount: shown ? state.failureCount : state.failureCount + 1,
      ),
    );
  }
}
