import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/ads/ad_service.dart';

enum BannerAdStatus { idle, loading, loaded, unavailable }

class BannerAdState extends Equatable {
  const BannerAdState({this.status = BannerAdStatus.idle, this.banner});

  final BannerAdStatus status;
  final BannerHandle? banner;

  @override
  List<Object?> get props => [status, banner];
}

/// Loads one banner for a placement and frees it when closed.
class BannerAdCubit extends Cubit<BannerAdState> {
  BannerAdCubit(this._ads, this._placement) : super(const BannerAdState());

  final AdService _ads;
  final AdPlacement _placement;
  int? _width;

  /// Loads a banner for [width]. Does nothing if one was already requested
  /// for this width.
  Future<void> load({required int width}) async {
    if (isClosed || width <= 0 || width == _width) return;
    _width = width;
    _release();
    emit(const BannerAdState(status: BannerAdStatus.loading));
    final banner = await _ads.loadBanner(_placement, width: width);
    if (isClosed || width != _width) {
      banner?.dispose();
      return;
    }
    emit(
      banner == null
          ? const BannerAdState(status: BannerAdStatus.unavailable)
          : BannerAdState(status: BannerAdStatus.loaded, banner: banner),
    );
  }

  void _release() => state.banner?.dispose();

  @override
  Future<void> close() {
    _release();
    return super.close();
  }
}
