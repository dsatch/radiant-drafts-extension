# Radiant Drafts

Changes to a live site that wait for somebody to approve them, for Radiant CMS on
Rails 8.

Radiant saves a page, layout, snippet or stylesheet straight to the site. With
this extension their forms have two more buttons, **Save for later** and **Send
for approval**. They keep what you've changed apart, so the site stays as it is
until somebody approves it.

Asking can be a choice, or something people have to do. Or a site can turn approval
off, and have only the history.

The [manual](docs/manual.md) is for the people who use it.

**This needs more testing before it's used on a live site.** Its tests pass on SQLite and MySQL 8.4, and it's been tried in a browser on a made-up site, with SQLite. It hasn't been tried on MariaDB, and its emails haven't been sent through a real mailbox.

## Using it

**Making a change.** Edit something as usual, then use **Save for later** or **Send
for approval** instead of Radiant's own buttons, with a note if you like. Several
people can each have a change to the same thing. Its form says when one is
waiting. New layouts, snippets, stylesheets and scripts can wait too, and aren't
made until they're approved. A person's new pages are made as drafts.

**The Changes tab.** Everybody sees their own changes. People who can
approve also see what's been sent for them to decide, with a count on the tab.

**Deciding.** A change shows what's different, by word, or side by side, or as a
preview of the page. *Look closely at* points out things that do more than change
words: scripts, forms, embedded pages, Radius tags, links to other sites, and
changes to the page's address, type or status. It's a help, not a guarantee, so
read the differences too. Then **Approve**, **Edit first**, or **Turn down** with
a reason.

**Layouts, snippets, stylesheets and scripts.** The change lists the published
pages it affects, including those that use it through another layout or snippet,
and previews any of them. Pages are found by looking for the name, so one that's
worked out by a tag or used by an extension's own screens isn't listed. Scripts,
and things that are new, have no preview.

**Several changes together.** Tick changes of yours that you haven't sent and give
them a name. The set is sent, approved, turned down and undone as one: either all
of it goes on the site or none does. Previews show the whole set.

**A time to go live.** Whoever approves can give a time, and whoever makes a
change can ask for one. It goes on the site at the first visit after that time, so
nothing has to be set up on the server. Pages kept by a cache or browser can show
the old version for a few minutes more. If the live version has been changed since
it was approved, it can't be saved, or whoever approved it can't approve changes
any more, it waits for approval again, says why, and people are emailed. The time is in the site's time zone (`local.timezone`).

**When the live page has changed too.** Changes to different parts of a page are
both kept. Where both changed the same part, whoever approves chooses.

**Undoing.** An approved change can be undone from its page under Changes. Only
what the change did is put back, and if that part has been edited since, you
choose. Undoing something that was new deletes it, unless it's been altered or
used since.

**History.** Every save of a page is kept as a version, whoever or whatever
saves it, with who it was and what changed. The page's form links to the list. Each
version can be compared with the one before or with the page now, and previewed.
Any of it can be put back: the page's form opens filled in with what was ticked, and
nothing changes until it's saved, or sent for approval by somebody who has to ask.
Administrators can delete a version, or all of a page's history. Layouts, snippets,
stylesheets and scripts have the same.

**Deleted pages.** A page that's deleted is kept for three months, with those below it.
Administrators can bring it back from **Changes → Deleted pages**, as a draft, in its
place and with its files, reader groups and history. Its changes, and its related pages
from the relations extension, don't come back.

## Who can approve

Administrators, and anybody an administrator ticks **Can approve changes** for on
their user page. They never have to ask, and can approve their own changes.

Somebody ticked who is limited to their group's pages can only approve changes to
those, and not ones that add or alter Radius tags, or that change a part only
administrators and designers can change. With the membership manager,
only administrators can approve a change to the fields that say who a group's
admins are.

Changes to layouts, snippets, stylesheets and scripts are seen and approved only by
administrators, and by designers with the tick.

## Who has to ask

An administrator chooses this under **Changes → Settings**:

- **Nobody**, to begin with. Sending a change is a choice.
- **People who are neither administrators nor designers**, which includes group
  admins.
- **Everybody who can't approve changes**, designers as well.

Somebody who has to ask finds only the two change buttons on a live page. They:

- can make new pages, or copy them, which start as drafts. To put one on the site
  they set its Status to Published and send it for approval.
- can save pages that aren't on the site, and can delete their own if they've
  never been on it.
- can't move or delete a live page, change who can see it, or use find and
  replace on it.
- can send changes to layouts, snippets, stylesheets and scripts if they're a
  designer, but not delete them or upload one.
- can't alter files that other people added or that a live page has attached.

These are checked when anything is saved in the admin, not only by leaving out
the buttons. Code that writes to the database without Rails' callbacks isn't
checked.

## AI assistants

With the [assistant extension](https://github.com/dsatch/radiant-assistant-extension),
people's AI assistants can suggest changes to pages, and new pages. It's off to
begin with. An administrator allows it under **Settings → Assistant**, and then
each person allows it for their own connection.

An assistant can suggest, see how its suggestions are going, and withdraw one
that nobody has worked on. It can't approve, publish, undo or delete, even if it
belongs to an administrator. Its suggestions wait under Changes, listed as
"Dean's assistant (Claude)", and a new page isn't made until it's approved.

It has the limits of the person it belongs to, and some of its own:

- It has to give the version of the page it read, so one that's changed since is
  noticed.
- Tags that don't exist, or aren't closed, are sent back to it with the reason.
- It can't change layouts, snippets, stylesheets, scripts or files, a page's
  layout, type, status or date, page parts that assistants aren't shown, or the
  fields that say who a group's admins are.
- It can have one suggestion waiting for each page, and ten altogether. The
  number is under **Changes → Settings**.

**Read every suggestion before approving it.** An assistant can be wrong, and
words on a page can mislead it into suggesting something nobody asked for. The
change says when an assistant wrote it. *Look closely at* also points out
characters that don't show. Its preview leaves out anything from other sites, as
a picture's address could send out what the assistant has read.

## Emails

People who can approve are emailed when a change is sent, and its author when
somebody else decides it. The emails say what it's to and link to the change, with
any note, but don't have the change in them. They're sent from the site's
`email.address`, or else the first administrator's address. They can be turned
off under **Changes → Settings**.

What assistants suggest is gathered into one email a day. It goes to everybody who
can approve something in it, including the person whose assistant it is, at the first
visit an hour or more after a suggestion is made.

## What a change includes

For a page, its title, address, breadcrumb, parts and their filters, fields, layout,
type, status and publishing date, and which files are attached to it, in their
order.

For the others, their name, contents and filter or content type.

Who can see or edit a page, and moving or deleting it, aren't included. A file
itself is added to Assets straight away, so it isn't private while a change waits. A page can only be given a new layout once that layout has
been approved.

## Installing

```ruby
gem "radiant_drafts", github: "dsatch/radiant-drafts-extension", branch: "rails8"
```

Then `bundle install`, copy and run its migrations, and restart.

The last ten decided changes to each page, layout and so on are kept, for
undoing, and older ones are deleted. The same goes for new layouts, snippets,
stylesheets and scripts, and suggested pages, that were turned down or undone. Suggestions that an
assistant withdraws are counted separately. The number is under
**Changes → Settings**. Changes that haven't been decided are never deleted.
The list of decided changes is in pages of twenty.

## How it works

A change is saved through the page form's own address, so anything that limits
who may edit a page limits changes to it. With the page permissions extension,
somebody limited to their group's pages can only make changes to those, and can't
add Radius tags.

Approving sends back a digest of what was on the screen: the page as it was, as it
is, and as it would be. If any of that has altered since, the approval is refused.

Stylesheets and scripts are those of the sheets extension, if it's installed.

The preview is drawn without being saved, in a frame where scripts and forms
can't run, as it has words in it that nobody has approved yet.

*Look closely at* reads a change as a browser would, so a script or address written
in codes is found as well. It looks for what's known, so it can't find everything.

History is kept by callbacks on layouts, snippets and pages, and on a page's parts,
fields and files. Stylesheets and scripts are pages. What was written to the database
without them is noticed at the next save, and kept as a version of its own. Versions are compressed. Each is kept until it's been out of
date for three months, and after that only the last ten are. Both numbers are
under **Changes → Settings**, and so is turning approval off. The settings are then
under **Settings → History**.

Texts too long to compare word by word are shown whole, before and after.

## Tests

`bundle exec rake test`

To run them on MySQL, make an empty database each time and name it:

`TEST_DATABASE_URL="trilogy://root@localhost/drafts_test?socket=/tmp/mysql.sock" bundle exec rake test`

## Credits and licence

By Dean Satchell. MIT licence.
