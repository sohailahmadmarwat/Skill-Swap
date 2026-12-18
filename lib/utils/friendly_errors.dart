import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

/// Turns technical errors into plain language that says what went wrong and
/// how to fix it. [action] completes the phrase "Could not ...".
String friendlyError(Object error, {String action = 'finish that'}) {
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' =>
        'You do not have permission to $action. Make sure your email is '
            'verified and you are part of this swap, then try again.',
      'unauthenticated' =>
        'Your sign-in has expired. Log out, sign in again, then retry.',
      'unavailable' || 'network-request-failed' || 'deadline-exceeded' =>
        'Could not $action because SkillSwap could not be reached. '
            'Check your internet connection and tap Retry.',
      'not-found' =>
        'This item no longer exists. Go back and refresh the list.',
      'resource-exhausted' =>
        'Too many attempts in a short time. Wait a minute, then try again.',
      'failed-precondition' || 'aborted' =>
        'Someone else changed this at the same time. Refresh and try again.',
      _ =>
        'Could not $action (error: ${error.code}). Check your connection '
            'and try again.',
    };
  }
  if (error is TimeoutException) {
    final detail = error.message?.trim();
    return 'This is taking too long${detail == null || detail.isEmpty ? '' : ' ($detail)'}. '
        'Check your connection and tap the button again — it is safe to retry.';
  }
  if (error is StateError) {
    final message = error.message.trim();
    if (message.contains('pending swap request already exists')) {
      return 'There is already a request waiting between you two. '
          'Open My Requests to see it.';
    }
    if (message.contains('already connected')) {
      return 'You are already connected. Open Messages to chat.';
    }
    if (message.contains('Only pending')) {
      return 'This was already answered by someone. Pull down or go back to '
          'refresh the list.';
    }
    return '$message Please try again.';
  }
  if (error is ArgumentError) {
    return '${error.message ?? 'Some information is not valid.'} '
        'Please check your input and try again.';
  }
  return 'Something went wrong while trying to $action. Please try again.';
}
