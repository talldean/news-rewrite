# News Rewrite privacy policy

<!-- The app shows the same text from NewsRewrite/Views/PrivacyPolicyView.swift. Change both together. -->

Last updated: December 20, 2026

News Rewrite is a news reader that rewrites headlines to state what each story reports. This page explains what information the app handles.

## The short version

- The app has no accounts, no advertising and no tracking of you or your device.
- The developer does not collect, store or sell information about you. The only record of reading is a daily count, per publisher, of how many headlines came on screen and how many stories were opened; it is not linked to you or your device.
- Like any app that uses the internet, it contacts other companies' servers to fetch news, and those servers see your device's internet address (IP address).

## What stays on your device

- Your settings (thumbnails on or off, hide paywalled stories, the publishers you mark as subscriptions), and a list of the headlines already counted, so each counts once. Your subscriptions are never sent to the server; you sign in to a publisher on its own page.
- A cache of headlines the app has already worked out, so they load faster next time.
- Headline rewriting by Apple's on-device model, when it is used. The article text is not sent anywhere for this.

None of this is sent to the developer. Deleting the app removes it.

## What the app contacts over the internet

- **The News Rewrite server.** The app downloads lists of stories and their rewritten headlines from a server run by the developer on Cloudflare. The request says only which news section is wanted. When a headline comes on screen, and when you open a story, the app also tells the server which story it was, and the server adds one to that day's count for the story's publisher. It keeps the counts only: not the story, the time, or anything that identifies you or your device. No request carries an account or a device identifier. Cloudflare, as the hosting company, processes your IP address to deliver the response, under its own privacy policy.
- **News publishers.** When the server has not already read a story, the app loads the publisher's page itself to read it. When thumbnails are switched on, pictures come from the publisher's servers. When you tap a story, the publisher's page opens in an in-app browser. In each case the publisher sees a visit from your IP address, as it would if you opened the page in a browser, and its own privacy policy applies. The app's background reading keeps no cookies.
- **Google News.** If the News Rewrite server cannot be reached, the app reads Google News' public feeds instead and follows their links to publishers. Google then sees a request from your IP address, under Google's privacy policy.

## How headlines are rewritten

The server reads publicly available articles and sends their text to Anthropic's Claude to write a headline. This happens on the server, ahead of time, and is the same for every user. Nothing about you or your device is part of it.

## Feedback

"Give feedback" opens your own mail app with a message you can edit before sending. If you send it, the developer receives your email address, what you wrote, and the app and system version that the form adds. This is used only to read and answer the feedback.

## Children

The app is not directed at children and does not knowingly collect information from anyone.

## Changes

If this policy changes, the new version will be posted on this page with a new date.

## Contact

Use "Give feedback" in the app, or open an issue at https://github.com/talldean/news-rewrite/issues.
