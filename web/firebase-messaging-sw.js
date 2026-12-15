// Shows notifications while SkillSwap is closed. The values are the public web
// configuration from lib/firebase_options.dart.
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyDHKCH7Oz82qbjEKInz-1dXRTPfWx4o4YQ',
  appId: '1:610023673672:web:902f497252447771946d7d',
  messagingSenderId: '610023673672',
  projectId: 'skill-swap-89bf0',
  authDomain: 'skill-swap-89bf0.firebaseapp.com',
  storageBucket: 'skill-swap-89bf0.firebasestorage.app',
});
firebase.messaging();
