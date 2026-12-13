# WATCHLIST – samlad återställnings- och utvecklingslista

Senast uppdaterad: 2026-12-10

Detta dokument sammanför kraven från Watchlist 13 och Watchlist 14 med den aktuella produktroadmapen. Det är en arbets- och verifieringslista, inte ett påstående om att alla funktioner redan är färdigtestade.

## Aktivt utvecklingsspår

- Repository: `72cbbw422f-alt/watch`
- Arbetsgren: `feature/richer-media-detail`
- PR: #2, öppen och fortfarande Draft.
- PR #1 (`fix/isolated-watchlist-persistence`) är också öppen som Draft enligt tidigare kontroll. Historiska commit-avstånd i äldre checklistversioner är inaktuella; kontrollera alltid aktuell jämförelse mot GitHub innan beslut. PR #2 ska granskas som en samlad diff mot `main` och får inte mergas utan uttryckligt godkännande.
- Historisk referens: Build 1270. Den är en beteende-/kvalitetsbaslinje, inte en version som ska återställas över den nyare koden.
- Inga ändringar får radera eller ersätta användardata, och ingen IPA får byggas eller levereras innan slutgranskningen är godkänd.

## Statusnyckel

- **Kod finns – verifiering återstår:** relevanta implementationer finns i grenen, men hela beteendet är inte bekräftat genom tester och fysisk iPhone/iPad-kontroll.
- **Delvis / behöver färdigställas:** en del av kravet finns, men hela användarflödet eller felhanteringen behöver slutföras.
- **Kontrollpunkt:** ska granskas särskilt; dokumentationen visar risk eller tidigare fel.
- **Senare fas:** ska inte blandas in i återställningsarbetet.

## Fas A – återställning och kvalitetssäkring före nästa IPA

### 0. Upptäckt och samlingssidor

- **Kod finns – riktad stabilitetsförbättring incheckad, CI inväntas:** Trendande, Populärt och Dolda pärlor har separata samlingssidor med Alla/Filmer/Serier-filter, rutnät och pull-to-refresh.
- [x] Samlingssidans antal titlar visar nu antalet efter aktivt filter, inte totalantalet före filtrering.
- [x] Samlingssidans hämtning använder request-ID så att ett äldre svar inte skriver över ett nyare resultat efter uppdatering/försök igen.
- [x] Endast titlar som passerar discovery-reglerna läggs in i samlingslistan.
- [x] Manga-sektionen hanterar nu tomt AniList-resultat med ett tydligt tomläge och försök igen i stället för att lämna en tom yta.
- [x] Manga-hämtning använder request-ID och ignorerar avbrutna/föråldrade svar.
- [ ] Verifiera visuellt att trend-, populär- och pärlsidorna fungerar på iPhone/iPad och att filter, antal, pull-to-refresh och detaljnavigering är konsekventa.
- [ ] Verifiera AniList-fel, tomt svar, retry, omslagsladdning och öppning av mangadetaljer.
- Kod: `936a3d4b6f99ce79c3d829f6cdaa5bcd5beca655` och `e9b2fa78a06b3c884cf85dd852bea6316e1d0cfe` (samlingssidor).
- Manga: `d172df8d3cfddde8a71ba2892463ba38be0e7f92`.
- GitHub Actions iOS Build #1468 / run `48515847814` och #1477 / run `48516138591` har båda godkänt simulatorbygge och hela enhetsteststeget. #1477 verifierar även de nyare migreringstesterna och bildhanteringsändringarna.

### 1. Varumärke och design

- [x] Fastställd designriktning: premium, filmisk, midnattsblå/grafit, silver/stål och återhållsam orange accent. Ingen grön WATCHLIST-accent.
- [x] Redigerbara SVG-original finns för appikon, wordmark och primär logotyp.
- [x] Ikongeneratorn läser den godkända, textfria PNG-källan `App/Assets.xcassets/AppIcon.appiconset/WatchlistAppIcon.PNG` och skapar `AppIcon.png` som asset catalog använder.
- [x] SVG-originalet har ändrats till full bleed så att iOS applicerar sin egen ikonmask.
- [x] CI har verifierat att macOS/Xcode kan läsa PNG-källan via NSImage och generera 1024×1024 `AppIcon.png` (körning #1468).
- [ ] Kontrollera att appens faktiska asset catalog använder rätt genererad ikon och att inga gamla PNG-källor eller alternativa logotyper oavsiktligt används.
- [ ] Visuell kontroll av ikon, wordmark, logotyp, färger, typografi och bottennavigation på fysisk iPhone och iPad.

### 2. Hemskärm

- **Kod finns – verifiering återstår:** hero-karusell, populära/trendande titlar, rekommendationer, Fortsätt titta, Up Next, kommande premiärer och streamingsektion finns i den aktuella implementationen.
- [ ] Säkerställ att alla överenskomna hyllor finns kvar och att film/serie-innehåll är balanserat.
- [ ] Fortsätt titta ska visa användarens aktiva titlar med korrekt nästa osedda avsnitt.
- [ ] Up Next ska vara en separat avsnittshylla och inte blandas ihop med Din lista eller Vill se.
- [ ] Kontrollera att rekommendationshyllan inte blinkar, hoppar i höjd eller visar ett falskt tomläge innan första hämtningen är klar.
- [ ] Kontrollera att parallella laddningar inte skriver över nyare resultat och att fel/tomlägen avslutar laddningsstatus.
- [ ] Varje hylla ska öppna rätt fullständig Visa alla-vy där det är beslutat.

### 3. Senast på streaming

- **Kod finns – verifiering återstår:** `internationalStreamingSection` finns i HomeView. Regionvalet har Sverige (`SE`) som standard, och sektionen laddas både vid val av region och via pull-to-refresh.
- [ ] En separat horisontell affischhylla per streamingtjänst.
- [ ] Rätt leverantörslogotyp och vanlig detaljnavigering från varje titel.
- [ ] Svensk region som standard och korrekt respekt för valt regionvärde.
- [ ] Endast verkligt nya/nyligen tillgängliga titlar får presenteras som nya.
- [ ] En tjänst utan aktuella titlar ska visa ett korrekt tomläge, aldrig gamla titlar som falska nyheter.
- [ ] Kontrollera datumgränser, dubbletter, regionfilter, API-fel, laddning och manuell uppdatering.
- [ ] Ingen separat parallell streamingdatabas eller duplicerad providerlogik får införas.

### 4. Progress och lokal avsnittskatalog

- **Kod finns – verifiering återstår:** CachedNextEpisode och lokal avsnittskatalog används av Progress/Upcoming. Progress har separat hantering av sparad avsnittsprogress och cache.
- [ ] Alla relevanta säsongers avsnitt ska lagras lokalt med stabila TMDB-avsnitts-ID:n.
- [ ] Nästa osedda avsnitt ska väljas lokalt när ett avsnitt markeras som sett; gamla säsonger ska inte hämtas om i onödan.
- [ ] Nya avsnitt och saknade säsonger ska hämtas utan att den befintliga katalogen raderas.
- [ ] Cache ska överleva databasstängning och omstart.
- [ ] Sparade avsnitt ska kunna visas utan nätverk.
- [ ] Återställning av avsnittsprogress får inte radera historikhändelser.
- [ ] Filmvisning från Progress ska registreras i filmhistoriken.
- [ ] Återställda/avmarkerade avsnitt får inte räknas som sedda i bibliotek, historik eller statistik.
- [x] Omtittningar ökar inte antalet unika sedda avsnitt.
- [x] Årsöversiktens omtittningar jämförs mot hela historiken, så en visning i valt år räknas som omtittning även om första visningen skedde tidigare år. Regressionstester täcker första visning, omtittning över årsskifte och flera omtittningar.

### 5. Återkomstbevakning för avklarade serier

- **Kod finns – riktad komplettering incheckad, CI inväntas:** `UpcomingView.refreshReturningSeriesIfNeeded()` kontrollerar valda avklarade serier mot TMDB med 24-timmarsintervall när Kommande-vyn öppnas.
- [x] Avklarad serie ligger kvar i återkomstbevakningen tills en ny säsong/episod upptäcks.
- [x] Ny säsong med framtida premiärdatum flyttar serien till `Bevakar` och den visas under Kommande.
- [x] Säsong som redan har premiärdatum i det förflutna och har avsnitt flyttar serien till `Tittar på`; lokal avsnittscache tvingas uppdateras.
- [x] En annonserad säsong med datum kan upptäckas även när TMDB ännu rapporterar 0 avsnitt; den stannar då i `Bevakar`.
- [x] Om TMDB inte har nya uppgifter ligger serien kvar i återkomstbevakningen.
- [ ] Viktig begränsning: kontrollen körs när Kommande-vyn öppnas, inte som en garanterad iOS-bakgrundsuppgift. Äkta bakgrundsbevakning ska planeras separat och får inte utlovas utan verifierad systemlösning.
- [ ] Kontrollera dubbletter, tidszoner, API-fel, rate limits, appstart och återförsök på fysisk enhet.
- Kodcommit: `66169a890518fb18fa3a3035fafccecef50523dd`.
- Testcommit: `96caecbcf175c1b072ede13a24fe8f3cd98a65ed` (fyra nya tester för 0 avsnitt, framtida säsong, redan premiärsatt säsong och säsong utan episoder).
- GitHub Actions iOS Build #1462 / run `48514946463` är skapad och väntar på körning.

### 6. Kalender och påminnelser

- **Kod finns – verifiering återstår:** PremiereCalendarView har Agenda- och Månadsläge, datumgruppering och separat påminnelsevy. Kalendern har direkt detaljnavigering i den aktuella grenen.
- [ ] Klick på titel från både agenda- och månadsvy ska öppna rätt MediaDetailView direkt.
- [x] Kalenderns affischbegäranden sänker nu prioriteten när raden försvinner ur vyn i stället för att avbrytas; fysisk kontroll av snabb scrollning återstår.
- [ ] Påminnelseklockan ska fungera separat från detaljnavigeringen.
- [ ] Skapa, ändra, ta bort och återställa påminnelser.
- [ ] Kontrollera behörighetsstatus när användaren återvänder från iOS-inställningarna.
- [ ] Kontrollera att notissynkronisering inte tappar eller dubbelbokar notiser vid parallella anrop/återförsök.
- [ ] Svensk region, datumgruppering och datumformat ska vara konsekventa.
- [ ] Jämför månadsvyn med produktkravet om kompakt datumväljare och större premiärlista; vecka-/agendaläge ska inte tappas bort.

### 7. Detaljsidor

- **Kod finns – verifiering återstår:** PR #2 innehåller en omfattande detaljsideuppgradering med TMDB-detaljer, personlig recension/betyg, streaming och anpassad liststatus.
- [ ] Film- och seriedetaljer ska granskas separat.
- [ ] Hero, affisch, bakgrund, metadata och säsongs-/avsnittsbilder ska visas stabilt utan att försvinna eller blinka.
- [ ] Betyg ska visa rätt källa, skala och röstunderlag. IMDb/Rotten Tomatoes får inte visas utan tillåten, verifierad datakälla.
- [ ] Rollista, produktionsteam, trailer, recensioner och liknande titlar ska ha fungerande laddnings-, tom- och fellägen.
- [ ] Status, favorit, personligt betyg, recension och egna listor ska sparas och överleva omstart.
- [ ] Borttagning från bibliotek/lista ska ha tydlig bekräftelse och får inte radera historik eller progress.
- [ ] TV-serier ska ha tydlig säsongs-/avsnittsvy och korrekta progressåtgärder.
- [ ] Kontrollera att ingen innehållssektion försvinner enbart för att dess asynkrona hämtning ännu inte startat.

### 8. Bibliotek, egna listor, historik och statistik

- [ ] Statusfilter för Vill se, Bevakar, Tittar på och Sedd samt film-/seriefilter.
- [ ] Rutnäts-/listvy, sökning, sortering, favoriter och egna listor.
- [ ] Synlig serieprogress ska visa sedda avsnitt i förhållande till totalen när totalen finns.
- [ ] Ändring av status/favorit ska spara robust och visa fel i stället för att svälja dem.
- [ ] Fel i en enskild snabbåtgärd får inte rulla tillbaka orelaterade osparade ändringar i samma ModelContext.
- [ ] Historiken ska visa separata visningstillfällen och tillåta säker borttagning av en enskild händelse.
- [ ] Rensning av omtittningar ska behålla första visningstillfället och titelns sedda-status.
- [x] Progress, historik och statistik använder separata identiteter för unik episod respektive visningstillfälle; omtittningar räknas som händelser utan att öka unika avsnitt.
- [x] Årsöversiktens omtittningsmått räknar mot hela historiken, inte bara det valda årets händelser.
- [ ] Årsöversikt, månadsfördelning och topplistor ska verifieras mot faktiska historikhändelser.

### 9. Backup, import, export och databas

- **Kontrollpunkt:** SwiftData har en explicit privat Watchlist-store i Application Support. Legacy-store-detektering och read-only-diagnostik finns. Det måste verifieras att verkliga användardata inte tappas vid uppgradering.
- [x] Migreringsverifieringen kräver nu exakt antal poster i varje samling och avvisar även dubbla stabila ID:n i destinationsdatabasen. En delmängdsmatchning får inte längre godkänna en destination som innehåller extra eller dubbla rader.
- [x] Fyra fokuserade regressionstester har lagts till: exakt matchning godkänns; extra destinationpost, dubbla ID:n och ändrat innehåll med samma ID avvisas.
- [ ] Regressionstesta hela migreringsflödet med extra/dubbla poster. Originaldatabasen ska alltid förbli orörd och completion-markören ska inte skrivas vid verifieringsfel.
- Kodcommit: `90e35dd0ed26eecdd835ac6c825ec777fbd6417a`.
- Testcommit: `53be1c9fe79e797e48f7517a5970f3c696150105` och `e9a6509a8ea398e8676c50bbe07baf721b89c4a5`.
- GitHub Actions iOS Build #1468 / run `48515847814`: SVG-ikongenering, XcodeGen, simulatorbygge och enhetstester har passerat. Körning #1477 / run `48516138591` har godkänt simulatorbygge; enhetstesterna körs och omfattar de nyare migreringstesterna och bildhanteringen.
- [ ] Bekräfta att Watchlist använder egen privat databas och inte delar App Group/SwiftData-store med Poddy eller andra appar.
- [ ] Testa befintlig databas från äldre versioner och säker migrering.
- [ ] Legacy-store ska aldrig raderas eller öppnas för skrivning som felsökningsgenväg.
- [ ] Avbruten migrering får inte starta en tom databas och dölja gamla poster.
- [ ] Backup/export och återställning/import ska bevara bibliotek, listor, progress, historik, betyg och påminnelser.
- [ ] Import ska vara idempotent: samma fil två gånger får inte skapa dubbletter.
- [ ] Importfel ska redovisas tydligt och får inte skriva över osparade ändringar.
- [x] Seenr-importens metadata-batcher rullas tillbaka vid avbrott eller sparfel; tidigare sparade checkpoints lämnas intakta.
- [x] Ogiltiga valfria episode TMDB-ID:n i `episode_watches` faller tillbaka till avsnittsnumret utan att progressposten tappas.
- [x] Dubbletter av samma serie/säsong/avsnitt bevarar ett giltigt TMDB-ID om någon av raderna innehåller ett sådant.
- [x] Ogiltiga valfria avsnitts-ID:n i `viewings` faller tillbaka till avsnittsnumret så att visningshistorik och progress kan bevaras; filmers TMDB-ID är fortsatt obligatoriskt.
- [x] Importen skiljer verifierade TMDB-ID:n från reservidentiteter så att ett fallback-ID från `viewings` aldrig skriver över ett giltigt ID från `episode_watches`.
- [x] Regressionstester för negativa/boolean-ID:n, ofullständiga koordinater och motstridiga men individuellt giltiga TMDB-ID:n passerar i CI #1500.
- [ ] Seenr-importen ska behandlas som separat importformat och förbli ej release-godkänd tills dess validering, migrering och transaktionssäkerhet är färdigtestade.

### 10. Bildhantering, nätverk och iPad

- **Kod finns – riktad stabilitetsändring incheckad, simulator-CI godkänd:** NukeUI LazyImage och bildnedskalning används brett. Kalenderns affischrad använder nu också `.onDisappear(.lowerPriority)`. Offscreen-affischer i Upptäck, Manga, Bibliotek och startsidans scrollbara hyllor sänker nu begärans prioritet i stället för att avbryta den när kortet lämnar skärmen. Startsidan behåller avsiktligt avbrytning för den stora hero-bakgrunden.
- [x] Ersätt onödigt `.onDisappear(.cancel)` för scrollbara affischer med `.onDisappear(.lowerPriority)` så snabb scrollning inte avbryter och startar om bildhämtningar i onödan.
- [ ] Verifiera på fysisk iPhone/iPad att omslag inte blinkar, försvinner eller börjar om vid snabb scrollning, flikbyte och återkomst till skärmen.
- [ ] Kontrollera minnestryck och att lågt prioriterade begäranden återupptas när korten blir synliga igen.
- Berörda commits: `750917573fa75a0d5aba4cb197a1742a963db170`, `54bedaab9cf245130a21ae4242c098af8b41670b`, `3355ddd6d37aafa2c06575b8abe96a3e3c140da7`, `00aadf7398ec743e65c960033778ec04c6c91446`.
- [ ] Inga omslag ska ladda in och sedan försvinna eller starta om i en loop.
- [ ] Kontrollera cache-policy, request-deduplicering, avbrutna hämtningar och minnestryck.
- [ ] Kontrollera att bakgrundsreparation inte konkurrerar ut synliga bilder.
- [ ] Kontrollera att gamla asynkrona svar inte skriver över nyare data.
- [ ] Nätverksfel ska lämna användbara tidigare data synliga och avsluta laddningsindikatorer.
- [ ] Kontrollera scrollflyt, snabb scrollning, minnesanvändning och laddningstider på fysisk iPhone.
- [ ] Kontrollera iPad-layout, tangentbord, safe areas, navigation och horisontell overflow.

### 11. CI och slutgranskning

- [x] Den vanliga iOS Build-workflowen är avsedd för simulatorbygge och enhetstester.
- [x] Automatisk IPA-trigger via `workflow_run` är borttagen från unsigned-IPA-workflowen.
- [x] IPA-workflowen är nu manuell och kräver en separat bekräftelse av att release-gaten är godkänd.
- [ ] Verifiera den uppdaterade icon-generatorn och workflowen i macOS CI.
- [x] Hela testsviten passerade på den samlade grenen i CI #1509 på commit `8f9c1bdbe280fdca223caf949f4abf29ebc63500`. Simulatorbygge, enhetsteststeg och job avslutades med success.
- [x] Föregående bildhanteringskedja passerade också i CI #1504 på commit `e5186aebf568a58db03c206616c938d61591bc7a`.
- [ ] Kontrollera att PR #2 och main inte har oavsiktliga divergenser eller saknade commits.
- [ ] Kontrollera versionsnummer/buildnummer och att ingen automatisk IPA skapas.
- [ ] Slutrapport ska redovisa färdigställda funktioner, verifierade funktioner, åtgärdade buggar, CI-resultat, kvarstående risker och releasebeslut.
- [ ] IPA får byggas först efter att samtliga kritiska punkter är godkända och användaren uttryckligen godkänt nästa testversion.

## Fas B – fortsatta produktfunktioner efter återställning

Följande ska planeras separat och får inte tränga undan stabilitetsarbetet i Fas A.

### Bekräftade produktspår att fortsätta med

- Fortsatt förfining av detaljsidorna enligt den låsta premiumriktningen.
- Fullständiga Visa alla-sidor och filter för startsidans hyllor.
- Förbättrad upptäcktsupplevelse och rekommendationer.
- Vidareutveckling av personliga omdömen och importerade Seenr-betyg när dataintegriteten är verifierad.
- Externa betygskällor först när API-/licensvillkor och datakällor är godkända.

### Förslag från W13 att prioritera efter återställning

- Tydligare arkiv för pausade eller avbrutna serier.
- Smartare gruppering av historik och serier efter aktivitet: nyligen sedda, inte sedda på länge och ännu inte påbörjade.
- Fortsatt förbättring av statusmodellen mellan Tittar på, Kommande, Avklarade och Arkiverade.

Dessa är produktförslag från W13 och ska inte felaktigt rapporteras som redan färdigimplementerade.

### Watchlist 1.1 och senare

- Utöka automatiska uppdateringar och bevakning i bakgrunden när distributions-/signeringsförutsättningarna tillåter det.
- Förbättra återkomstbevakning och notiser utan att göra appen beroende av att användaren öppnar den manuellt.
- Eventuella funktioner som kräver Apple Developer-konto eller nya systembehörigheter ska planeras när kontot finns och testas separat.

## Aktuell kodstatus 2026-12-10

- Senaste ändringar i denna arbetsomgång ligger på `feature/richer-media-detail`.
- `bd45f1189df8af1a8e9bb433556b70af244764a4`: IPA-workflowen skyddad med manuell start och explicit release-gate.
- `81e58bacb0916e7724aeda9c229ec4ba8908e832`: appikongeneratorn ändrad till SVG-originalet.
- `01eadc09a67b0d0b97c30859f8ab9276d3ed627c`: SVG-originalet ändrat till full bleed för iOS-maskning.
- `66169a890518fb18fa3a3035fafccecef50523dd`: återkomstbevakning återaktiverar nu redan premiärsatta säsonger som Tittar på och accepterar annonserade säsonger utan avsnittsräkning.
- `96caecbcf175c1b072ede13a24fe8f3cd98a65ed`: fyra regressionstester tillagda för återkomststatus.
- `936a3d4b6f99ce79c3d829f6cdaa5bcd5beca655` och `e9b2fa78a06b3c884cf85dd852bea6316e1d0cfe`: stabilare samlingssidors uppdatering, korrekt filtrerat antal och discovery-filter.
- `d172df8d3cfddde8a71ba2892463ba38be0e7f92`: tydligt tomläge och skydd mot föråldrade svar i Manga/AniList-sektionen.
- Senast verifierade kodcommit: `8f9c1bdbe280fdca223caf949f4abf29ebc63500`. Efter den verifieringen uppdaterades endast denna checklista i commit `70032fd403bc054573c53a5013bd51e87c57bf65`.
- GitHub Actions iOS Build #1500 / run `48529550725` är slutförd med `success` på commit `fbfca7956af734adc0998da303b7e7923c514644`. Simulatorbygge och samtliga 209 enhetstester passerade.
- GitHub Actions iOS Build #1509 / run `48540181623` är slutförd med `success` på commit `8f9c1bdbe280fdca223caf949f4abf29ebc63500`. Simulatorbygge och hela enhetsteststeget passerade.
- Statistikfixen för omtittningar över årsskiften är incheckad i `ecba89a`, `f612191` och `b0d9ffb`; Swift key-path-syntax korrigerades i `8f9c1bd`.
- Ingen IPA har byggts i denna arbetsomgång.
- Ingen fysisk iPhone-/iPad-testning har utförts i denna arbetsomgång.

## Arbetsregel

Arbeta vidare i en sammanhängande kedja. Ändra inte utvecklingsgren, återställ inte till Build 1270, slå inte ihop PR:er och bygg inte IPA utan att först verifiera att det är rätt och säkert. Om en punkt inte kan verifieras ska den stå som öppen – inte markeras som klar.


### Seenr-import – senaste verifieringsspår 2026-12-10

- `f4bb6060ea7de0ad63a245584a51ead864ac44b5`: regressionstest för dubblettrader och giltigt avsnitts-ID.
- GitHub Actions iOS Build #1485 / run `48522915439`: simulatorbygge och hela enhetsteststeget godkända.
- `36d47c3987fb11be36ef29c8cdf4adbce6b00c75` och `e820bd813dc9d6a9d3fece4fd1c8430c8a1e2fca`: avsnittsvisningar med ogiltigt valfritt TMDB-ID behålls med avsnittsnummer som reservidentitet; film-ID förblir obligatoriskt.
- `94c0730e816b32e5a84cc4b46a2e6855d95a6bda` och `95d57849536597fe73408a482d4f9ea1a87fb612`: integrationstest för att avsnittsprogress och visningshistorik överlever negativa/boolean-ID:n.
- Körning #1486 byggde simulatorappen men föll i ett test för varning om ofullständiga avsnittskoordinater. Avkodaren korrigerades därefter. Körning #1494 på äldre commit `639eb919` föll i samma varningsrelaterade test; den senare korrigeringen och efterföljande ID-precedensskydd verifierades i #1500. Ingen fysisk enhetstestning är gjord och ingen IPA har byggts.
- `1074dec4fbc20e8151242337ddca77266c5d40f2`, `deee6b2bec2d5ed6b19b10574290435d4a64e248` och `4600e3c343804440d9565dfe7eb6001d64c2f1fb`: validerat ID skiljs från fallback och regressionstestet verifierar att ett giltigt ID från `episode_watches` inte skrivs över. Denna utökade testversion inväntar CI.


## Verifieringsuppdatering – 2026-12-10, CI #1500

- Aktuell verifierad commit: `fbfca7956af734adc0998da303b7e7923c514644` på `feature/richer-media-detail`.
- GitHub Actions iOS Build #1500 / run `48529550725`: **success**. XcodeGen, appikongenerering, simulatorbygge och hela enhetsteststeget är godkända. Testsviten rapporterade 209 tester utan fel.
- Regressionstäckningen omfattar att ogiltiga valfria episode-TMDB-ID:n inte tappar progress/historik, att poster med giltigt avsnitts-ID men ofullständiga koordinater ger en specifik varning, samt att ett giltigt ID från `episode_watches` inte skrivs över av ett annat giltigt men motstridigt ID från `viewings`. Samma företräde gäller både progress och historikhändelser.
- #1494 på commit `639eb919` misslyckades i varningstestet eftersom den körde äldre kod. Det är inte senaste commit och ska inte beskrivas som ett fel i #1500.
- PR #2 är fortsatt öppen och Draft. Ingen merge har gjorts.
- Ingen fysisk iPhone-/iPad-testning har utförts. Ingen IPA har byggts eller levererats.
- Nästa steg: fortsätt slutgranskningen av Fas A och håll release-gaten stängd tills kritiska manuella kontroller är genomförda.


## Verifieringsuppdatering – 2026-12-10, CI #1509

- Senast verifierade kodcommit: `8f9c1bdbe280fdca223caf949f4abf29ebc63500` på `feature/richer-media-detail`. Därefter uppdaterades endast denna checklista i `70032fd403bc054573c53a5013bd51e87c57bf65`.
- GitHub Actions iOS Build #1509 / run `48540181623`: **success**. Xcode-val, XcodeGen, appikongenerering, simulatorbygge och enhetsteststeget passerade.
- Årsöversiktens omtittningsmått korrigerades så att tidigare års första visning beaktas när valt års omtittningar räknas. Tre regressionstester täcker årsskifte, första visning och flera omtittningar.
- CI #1504 / run `48537175462` godkände också föregående bildhanteringsändringar.
- PR #2 är fortsatt öppen och Draft. Ingen merge har gjorts.
- Ingen fysisk iPhone-/iPad-testning har utförts. Ingen IPA har byggts eller levererats.
- Nästa steg: fortsätt granskning av UI-prestanda, bildstabilitet, kalendern och detaljflöden. Release-gaten är fortsatt stängd.
