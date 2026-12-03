importScripts('firebase-push-config.js');

if (self.plannerFirebaseConfig?.projectId) {
  importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js');
  importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js');
  firebase.initializeApp(self.plannerFirebaseConfig);
  firebase.messaging();
}
