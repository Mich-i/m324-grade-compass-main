import { bootstrapApplication } from '@angular/platform-browser';
import { appConfig } from './app/app.config';
import { App } from './app/app';

// Kein eigenes console.error noetig: Schlaegt der Start fehl, meldet der Browser
// das abgelehnte Promise selbst in der Konsole ("Uncaught (in promise)").
bootstrapApplication(App, appConfig);
