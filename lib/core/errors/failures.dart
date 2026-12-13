import 'package:equatable/equatable.dart';

abstract class Failure extends Equatable {
  final String message;

  const Failure({required this.message});

  @override
  List<Object?> get props => [message];

  @override
  String toString() {
    return message;
  }
}

class ServerFailure extends Failure {
  const ServerFailure({required super.message, this.requestId});

  /// Correlation reference for support/debugging; never an auth credential.
  final String? requestId;

  @override
  List<Object?> get props => [message, requestId];
}
