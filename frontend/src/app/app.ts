import { Component, inject } from '@angular/core';
import { RouterOutlet } from '@angular/router';
import { VersionService } from './core/version.service';
import { ViewAsBannerComponent } from './shared/view-as-banner.component';

@Component({
  selector: 'app-root',
  imports: [RouterOutlet, ViewAsBannerComponent],
  template: '<router-outlet /><app-view-as-banner />',
  styles: [`:host { display: block; }`],
})
export class App {
  constructor() {
    inject(VersionService).start();
  }
}
