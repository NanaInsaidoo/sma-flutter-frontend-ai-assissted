// This worker only receives opt-in alerts. Keep the lock screen free of school
// and family details even if a provider supplies a more descriptive payload.
self.addEventListener('push', event => {
  event.waitUntil(self.registration.showNotification('SMA', {
    body: 'You have a new school message. Sign in to read it.',
    tag: 'sma-messages',
    icon: '/icons/Icon-192.png',
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    const app = windows.find(client => new URL(client.url).origin === self.location.origin);
    return app ? app.focus() : self.clients.openWindow('/');
  })());
});
