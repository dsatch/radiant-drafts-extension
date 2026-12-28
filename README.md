# Radiant Drafts

Changes to live pages that wait for somebody to approve them, for Radiant CMS on
Rails 8.

Radiant saves a page straight to the site. With this extension the page form has
two more buttons, **Save for later** and **Send for approval**. They keep what
you've changed apart from the page, so the site stays as it is until
somebody approves it.

Asking can be a choice, or something people have to do.

It's being built in steps. So far it covers changes to pages, and new pages. Still
to come are layouts, snippets and stylesheets, several changes sent together, and
a time for a change to go live.

## Using it

**Making a change.** Edit a page as usual, then use **Save for later** or **Send
for approval** instead of Radiant's own buttons, with a note if you like. Several
people can each have a change to the same page. The page's form says when one is
waiting.

**The Changes tab.** Everybody sees their own changes. People who can
approve also see what's been sent for them to decide, with a count on the tab.

**Deciding.** A change shows what's different, by word, or side by side, or as a
preview of the page. *Look closely at* points out things that do more than change
words: scripts, forms, embedded pages, Radius tags, links to other sites, and
changes to the page's address, type or status. It's a help, not a guarantee, so
read the differences too. Then **Approve**, **Edit first**, or **Turn down** with
a reason.

**When the live page has changed too.** Changes to different parts of a page are
both kept. Where both changed the same part, whoever approves chooses.

**Undoing.** An approved change can be undone from its page under Changes. Only
what the change did is put back, and if that part has been edited since, you
choose.

## Who can approve

Administrators, and anybody an administrator ticks **Can approve changes** for on
their user page. They never have to ask, and can approve their own changes.

Somebody ticked who is limited to their group's pages can only approve changes to
those, and not ones that add or alter Radius tags. With the membership manager,
only administrators can approve a change to the fields that say who a group's
admins are.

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
- can't alter layouts, snippets, stylesheets or scripts, or files that other
  people added or that a live page has attached.

These are checked when anything is saved in the admin, not only by leaving out
the buttons. Code that writes to the database without Rails' callbacks isn't
checked.

## Emails

People who can approve are emailed when a change is sent, and its author when
somebody else decides it. The emails say which page and link to the change, with
any note, but don't have the change in them. They're sent from the site's
`email.address`, or else the first administrator's address. They can be turned
off under **Changes → Settings**.

## What a change includes

A page's title, address, breadcrumb, parts and their filters, fields, layout,
type, status and publishing date, and which files are attached to it, in their
order.

Who can see or edit the page, and moving or deleting it, aren't included. A file
itself is added to Assets straight away, so it isn't private while a change waits.

## Installing

```ruby
gem "radiant_drafts", github: "dsatch/radiant-drafts-extension", branch: "rails8"
```

Then `bundle install`, copy and run its migrations, and restart.

The last ten decided changes to each page are kept, for undoing. The number is
under **Changes → Settings**.

## How it works

A change is saved through the page form's own address, so anything that limits
who may edit a page limits changes to it. With the page permissions extension,
somebody limited to their group's pages can only make changes to those, and can't
add Radius tags.

The preview is drawn without being saved, in a frame where scripts and forms
can't run, as it has words in it that nobody has approved yet.

## Tests

`bundle exec rake test`

## Credits and licence

By Dean Satchell. MIT licence.
