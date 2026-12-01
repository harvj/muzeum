# v0.9.4-rc.5 Song association presentation

Commit `de4b25dc6419b20a4b2022d9bfdb7cc61742844d`. [Protected review](https://github.com/harvj/muzeum/pull/88), [exact release CI](https://github.com/harvj/muzeum/actions/runs/46659908654), [PR CI](https://github.com/harvj/muzeum/actions/runs/46659918680), and [disposable staging and rollback](https://github.com/harvj/muzeum/actions/runs/46659913374).

Existing Song proposals use the established Resolution context divider, spacing and section heading. The title links to its Song page in the choice label. The link keeps independent native activation. The preview uses the same divider and spacing when Song proposals appear. The native checkbox remains unchecked by default, and the radio branch continues to default to leaving the association open. There are no shared CSS, application logic, or schema changes.

The authenticated disposable Vampire workflow navigates to the Song through its title and monitors the checkbox for a change event. It then revisits the proposal, toggles it through the label text, and completes the ordinary confirmation. The direct Play workflow confirms both recording versions remain available. Screenshots cover both themes and viewport sizes. Fixture identifiers and observation counts are disposable.

- Desktop [light](song-association-desktop-light.png) · [dark](song-association-desktop-dark.png)
- Mobile [light](song-association-mobile-light.png) · [dark](song-association-mobile-dark.png)

## Production

Deployment 8197787252 succeeded. The first local staging attempt stopped on a missing temporary Capistrano Gemfile. Staging was retried with the installed bundle, and the exact commit and artifact seals were verified before activation.

The [running artifact](muzeum-artifact.json) matched staging. The [production acceptance](acceptance.txt) confirmed HTTP 200 health, the rc.5 footer, Auth discovery and route protection, active web and Solid Queue processes, unchanged catalog and decision fingerprints, and unchanged neighboring service process identities. The [rc.4 rollback seal](rollback-artifact.json) was reverified. [Signed Shell](signed-preflight.txt) passed on the running commit.
