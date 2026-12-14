import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/semantics.dart';

/// Off unless the app is built with --dart-define=USE_FIREBASE_EMULATORS=true.
/// Used by the two-user browser test; ports match firebase.json.
const useFirebaseEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');

Future<void> connectToFirebaseEmulators() async {
  // The browser test finds controls the way a screen reader does.
  SemanticsBinding.instance.ensureSemantics();
  const host = '127.0.0.1';
  await FirebaseAuth.instance.useAuthEmulator(host, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(host, 8180);
  await FirebaseStorage.instance.useStorageEmulator(host, 9199);
}
