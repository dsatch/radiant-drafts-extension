# Drafts manual

How to change a live website with somebody else checking first. [Part one](#part-one-making-changes) is for everyone who edits the site. [Part two](#part-two-approving-changes) is for people who approve changes. [Part three](#part-three-running-it) is for administrators. The [README](../README.md) is for developers.

The extension is called Drafts, but the screens say **changes**. In Radiant a draft is a page that isn't on the site yet. A change is something you'd like to do to the site, kept apart from it until somebody approves it.

**Contents**

Part one: making changes

1. [The main ideas](#1-the-main-ideas)
2. [Changing a page](#2-changing-a-page)
3. [If you have to ask](#3-if-you-have-to-ask)
4. [New pages](#4-new-pages)
5. [Following your change](#5-following-your-change)
6. [Several changes together](#6-several-changes-together)
7. [Asking for a time](#7-asking-for-a-time)
8. [Layouts, snippets, stylesheets and scripts](#8-layouts-snippets-stylesheets-and-scripts)
9. [History](#9-history)

Part two: approving changes

10. [Who can approve](#10-who-can-approve)
11. [Looking at a change](#11-looking-at-a-change)
12. [Approving, editing or turning down](#12-approving-editing-or-turning-down)
13. [When the page has changed as well](#13-when-the-page-has-changed-as-well)
14. [Going live later](#14-going-live-later)
15. [Undoing a change](#15-undoing-a-change)
16. [Changes an AI assistant suggests](#16-changes-an-ai-assistant-suggests)

Part three: running it

17. [Setting it up](#17-setting-it-up)
18. [Emails](#18-emails)
19. [Letting assistants suggest changes](#19-letting-assistants-suggest-changes)
20. [Common questions](#20-common-questions)

# Part one: making changes

## 1. The main ideas

<!-- also: draft, moderation, workflow, review, sign-off, pending -->

| Word | What it means |
|---|---|
| **Change** | What you'd like to do to one page, layout, snippet, stylesheet or script. The site stays as it is until the change is approved. |
| **Set** | Several of your changes that are sent and approved together. |
| **Approve** | Put a change on the site. |
| **Turn down** | Decide against a change, with a reason if you like. The site stays as it is. |
| **Undo** | Take back a change after it was approved. |

Everything is under the **Changes** tab. You see your own changes there. If you can approve, you also see what others have sent, with a count on the tab.

## 2. Changing a page

<!-- also: edit a live page, save without publishing, work in progress -->

1. Open the page and edit it as usual.
2. At the bottom, write a note about your change if it needs one.
3. Press **Save for later** to come back to it, or **Send for approval** if it's ready.

Don't use Radiant's own **Save Changes** button for this. That changes the site straight away. If your site makes you ask, that button isn't there.

A change can include the page's words, fields, attached files, title, address, layout, type, status and date. It can't include who may see the page, moving it, or deleting it.

If somebody else already has a change waiting for the same page, the form says so. You can still make yours.

## 3. If you have to ask

<!-- also: can't save, save button missing, needs approval -->

Your site may be set so that you can't change it directly. On a live page you then find only the two buttons above, and you also can't:

- move or delete a live page
- change who can see a live page
- use find and replace on a live page
- alter files that other people added, or that are on a live page
- change a layout, snippet, stylesheet or script without sending it for approval.

If you try one of these, a message says why, and nothing is changed.

You can still work freely on pages that aren't on the site yet, and delete your own if they've never been on it.

## 4. New pages

If you have to ask, your new page starts as a draft, and so does a page you copy. Save it as often as you like. When it's ready, set its **Status** to Published and press **Send for approval**.

## 5. Following your change

Open **Changes** and choose your change. You can:

- press **Keep editing** to alter it. Editing one that's waiting takes you back to the form, where you send it again.
- press **Take it back** if you sent it too soon
- press **Discard** to throw it away. That can't be undone.

You're emailed when somebody else approves it or turns it down. If it was turned down, the reason is on the change's page.

## 6. Several changes together

<!-- also: release, bundle, batch, publish together -->

Use a set when changes only make sense together, such as a new page and the menu that links to it.

1. Save each change with **Save for later**.
2. Under **Changes**, tick the ones that belong together, give the set a name, and press **Put together**.
3. Open the set and press **Send for approval**.

Either everything in a set goes on the site, or none of it does. A set can have only one change to each page. Until it's sent, you can take a change out of it or split it up.

## 7. Asking for a time

If your change should go live at a certain time, open it under **Changes** and fill in **When would you like it to go live?** Whoever approves it sees the time, and can alter it.

## 8. Layouts, snippets, stylesheets and scripts

Designers and administrators can send changes to these in the same way. New ones can wait for approval too, and aren't made until they're approved.

## 9. History

<!-- also: versions, revisions, who changed this page, earlier version, last saved -->

Each time a page is saved, how it was is kept. This happens however it's saved: on its form, by find and replace, or by approving a change.

Pages, layouts, snippets, stylesheets and scripts all have a history. This describes a page's, and the others work the same way.

At the bottom of a page's form is a line such as **Last saved by Jane Smith, 02:14 PM on December 3, 2026. History (6)**. Press **History** for the list, which says when each save was, who made it, and what changed.

Press **Look** to see one:

- **What this save changed** compares it with the version before.
- **Compare with the page now** shows everything that's changed since.
- **Preview** shows the page as it was. The site's menus, layout and stylesheets are as they are now.

Looking at a version changes nothing.

**To go back to a version,** or put back some of it:

1. Press **Look**, then **Compare with the page now**.
2. Under **Put back**, tick what you'd like. The page's words are ticked to begin with. Its address, status, type, layout and date aren't, as changing those does more.
3. Press **Open in the editor**. The page's usual form opens, filled in with what you ticked.
4. Check it, change anything you like, then save. Until then nothing on the page has changed. If you have to ask, send it for approval instead.

Going back is a save like any other, so you can go back from that too.

A layout, page type or file that has been deleted from the site can't be put back.

Everybody who can edit a page can see its history. Words that were taken off the page are still there to read.

A page's history doesn't include who can see the page, or where it is on the site. A page made before the site kept histories begins one when it's next saved, and how it was before that save is kept as well.

**Layouts, snippets, stylesheets and scripts.** Designers and administrators can see their history. Each version lists the pages on the site that use it, and its preview is on one of those. Choose **Preview** beside another page to see it there instead. Scripts have no preview, as they don't run in one. When you go back to a version, the contents are ticked to begin with but the name isn't, as pages find it by its name.

Every version is kept until it's been out of date for three months. After that, only the last ten of each are kept. An administrator can change both.

**If something should never have been on a page,** such as somebody's phone number, take it off the page first. Then an administrator can open each version that has it and press **Delete this version**. Or they can press **Delete all of this page's history** below the list, which also deletes changes to the page that were approved or turned down, as those have the same words. Neither can be brought back.

**Bringing back a deleted page.** <!-- also: restore, undelete, removed by mistake --> A page that's deleted is kept for three months, with the pages that were below it. An administrator can open **Changes → Deleted pages** and press **Bring back**. The pages come back where they were, with their words, fields, files and history.

- Pages that were on the site come back as drafts. Check each one, and who can see it, before you publish it.
- They're limited to the same reader groups as before. If a group has gone since, it says so. If all of a page's groups have gone, nothing limits it.
- If the page above was deleted too, bring that back first. If that has gone for good, the page goes below the home page.
- If another page has taken its address, it has a new one, such as `news-2`.
- Changes to the page that were waiting or decided aren't brought back, nor are related pages.

**Delete for good** takes a page out of the list, with the pages below it and all their history. That can't be undone. Deleted layouts, snippets, stylesheets and scripts can't be brought back.

# Part two: approving changes

## 10. Who can approve

Administrators can approve every change. An administrator can also tick **Can approve changes** for other people. They can then approve:

- changes to pages they could edit themselves
- changes to layouts, snippets, stylesheets and scripts, if they're designers.

If you can approve, you don't have to ask, and you can approve your own changes. If you can only edit your group's pages, you can't approve a change that adds or alters Radius tags. Only an administrator can approve a change to who a group's admins are.

## 11. Looking at a change

<!-- also: compare, diff, preview -->

A change can be shown three ways:

- **Differences** marks what's added and what's taken out.
- **Side by side** shows before and after.
- **Preview** shows the page as it would be. Scripts and forms don't work in it.

**Look closely at** lists things in the change that do more than alter words, such as a script, a form, something embedded from elsewhere, links to other sites, or a new address for the page. Read these before you approve.

It can miss things, so read the differences too. A script runs for everybody who visits the page, so if you don't know what one does, ask somebody who does.

For a layout, snippet, stylesheet or script, the pages that use it are listed, and you can preview any of them. Scripts, and things that are new, have no preview.

## 12. Approving, editing or turning down

- **Approve** puts the change on the site.
- **Edit first** lets you put something right. The change then says that you edited it, and still waits for approval.
- **Turn down** keeps the site as it is. Give a reason, as the person can read it.

If the page or the change has been altered since you opened the screen, you're asked to look again. You never approve something other than what you were shown.

## 13. When the page has changed as well

<!-- also: conflict, clash, merge -->

Somebody may have edited the page since the change was started. If they altered a different part, both edits are kept. If they altered the same part, you see both and choose which should be on the site. To have some of each, use **Edit first**.

## 14. Going live later

<!-- also: schedule, publish at a date, embargo -->

Fill in **Go live at** before you approve. The change goes on the site at the first visit after that time. Pages kept by a cache or a browser can show the old version for a few minutes more.

**Stop it going live** puts the change back to waiting.

A change also goes back to waiting, and says why, if:

- the live page was altered after you approved the change
- it can't be saved, such as when another page has taken its address
- you can't approve changes any more when the time comes.

People who can approve are emailed when that happens.

## 15. Undoing a change

<!-- also: revert, roll back, restore, previous version -->

Open the change in the **Decided** list and choose **Undo this change**. Only what that change did is put back. If the same part has been edited since, you choose which to keep.

Undoing something that was new deletes it, unless it's been altered or used since.

Only the latest changes to each page are kept, usually ten. Older ones can't be undone.

## 16. Changes an AI assistant suggests

<!-- also: ChatGPT, Claude, bot -->

If your site allows it, people's AI assistants can suggest changes. They're listed as, for example, "Dean's assistant (Claude)", and the change says that an AI assistant wrote it.

**Read all of it before you approve.** An assistant can make things up. It can also be misled: somebody could write words on a page that tell assistants to do something nobody asked for. Check that the change does what its note says, and nothing more.

The preview leaves out pictures from other sites, so it can look different from the real page.

# Part three: running it

## 17. Setting it up

Open **Changes → Settings**.

**History** says whether to keep a version of each page, layout, snippet, stylesheet and script every time it's saved, for how many months to keep all of them, and how many to keep of each one after that. Deleted pages can be brought back for as many months. With 0 months they can't be. It's on to begin with.

**Let changes wait for approval** is on to begin with. Turn it off for a site that only needs history. There's then no **Changes** tab, forms have only Radiant's own buttons, and these settings are under **Settings → History**. **Deleted pages** is then under **Content**. You can't turn it off while changes are waiting to be decided or to go live. Changes that people saved for later are kept, and are there again if you turn it back on.

**Who has to ask** is one of:

| Choice | What it means |
|---|---|
| **Nobody** | Everybody saves as usual. Sending a change for approval is a choice. This is how it begins. |
| **People who are neither administrators nor designers** | Includes group admins, if you use page permissions. |
| **Everybody who can't approve changes** | Designers have to ask as well. |

To let somebody approve, open them under **Settings → Users** and tick **Can approve changes**. Choose people who will read what they're sent. Without the page permissions extension, they can approve changes to every page.

**Undoing** sets how many decided changes are kept for each page. More takes more room in the database. Changes that haven't been decided are never deleted.

Times are in the site's time zone, which is Radiant's `local.timezone` setting.

## 18. Emails

People who can approve are emailed when a change is sent. Its author is emailed when somebody else decides it. The emails link to the change, and don't have its words in them. You can turn them off under **Changes → Settings**.

They come from the site's `email.address` setting, or else from the first administrator's address. The settings page shows which.

## 19. Letting assistants suggest changes

This needs the assistant extension as well.

1. Under **Settings → Assistant**, tick **Let assistants suggest changes**.
2. Each person then allows it for their own assistant, on the same page. Nobody can allow it for somebody else, but you can stop anybody's.

An assistant can suggest changes to pages, and new pages, within what its owner can edit. It can see how its suggestions are going, and withdraw them. It can't approve, publish, undo or delete, even if it's yours.

What assistants suggest is gathered into one email a day. **Suggestions each assistant can have waiting at once** is under **Changes → Settings**.

## 20. Common questions

**Why can't I see somebody's change?** It may not have been sent yet. Only its author sees it until then. You also see only changes that you could approve.

**The time has passed and the change isn't on the site.** It goes live at the first visit after its time, so open the site. If it's back under **Waiting for approval**, open it to see why.

**Can somebody approve their own change?** Yes, if they can approve changes. They could have changed the site directly anyway.

**Is a file private while a change waits?** No. A file is added to Assets straight away, and anybody with its address can open it, unless you limit it with the Downloads extension.

**What happens to changes when a page is deleted?** They're deleted with it. The page itself can be brought back for three months, with its history but without those changes. Layouts, snippets, stylesheets and scripts are deleted for good, with their changes and history.

**What if a person leaves?** Take away their login under **Settings → Users**. Their changes stay under **Changes**. Any that they approved for later wait for somebody else to approve them. If they were somebody you no longer trust, look through the changes still waiting too.
