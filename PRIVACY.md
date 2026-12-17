# Ourverse Privacy Policy

_Last updated: December 18, 2026_

Ourverse is a private space for two people. This policy explains what the app stores, who can see it and how to delete it.

## What we store
| Data | Why |
|---|---|
| Email address and password (hashed by the auth provider) | To sign you in |
| Display name and app language | To show your name to your partner and pick the language of questions |
| Profile photo (optional) | To show your picture to your partner |
| Relationship start date and shared time zone | To count your days together |
| Diary entries and photos | To share memories with your partner |
| Answers to daily questions | To reveal them to your partner once you have both answered |

Photos, including the profile photo, are resized and have their metadata (including location) removed on your device before upload.

## What we do not do
- No advertising, no tracking, no analytics or third-party SDKs that profile you.
- No public profiles or public sharing. Nothing is sold or shared with third parties.

## Who can see your data
Only you and your partner, and only while your shared space is active (your profile photo is visible only to you while you have no partner). Answers stay hidden from your partner until both of you have answered. After a disconnect or an account deletion, nobody can see that space's diary or questions anymore.

## Where data lives
Data is stored with [Supabase](https://supabase.com) (database, authentication and private file storage) in the Singapore region. Photos are only reachable through short-lived signed links. Your session token is kept in the iOS Keychain or in Android encrypted storage.

On your device, the app keeps a cache of your shared space and unsent drafts so it works offline. Signing out clears it. The home-screen widget only stores your start date, time zone and, if you allow it, your names. It never stores diary entries or answers.

## Deleting your data
In the app, open **Us → Delete account**. This immediately:
- archives your shared space, so neither of you can view it;
- permanently deletes your account, your profile photo and the diary entries, photos and answers you wrote (photo files are erased from storage by an automatic cleanup that runs every hour);
- signs you out.

Your partner's own entries and answers are not deleted, but no one can see them. Copies of photos that were already downloaded to another device may remain on that device.

Photos you remove from an entry, a profile photo you replace or remove, and uploads that were never used are erased the same way within a few hours.

## Children
Ourverse is not directed at children under 13.

## Changes
Changes to this policy will be published in this file with a new date.

## Contact
Questions or requests: open an issue on this project's GitHub repository.
