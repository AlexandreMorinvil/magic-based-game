# 3D Elemental Combat Game — Long-Term Design Vision

> This document describes the full long-term vision. It is reference material only.
> What to build right now is defined in the current milestone prompt, not here.

## 1. Project Overview

I want to build a 3D elemental combat game in Godot 4 (GDScript, Compatibility renderer so it can export to both web and desktop).

Players control elemental magic inspired by "bending" in Avatar: The Last Airbender — manipulating elements and the environment to fight each other.

The game should have its own identity and style (inspired by Avatar, not copying it), because later I will add other, non-elemental magic systems that players can choose between.

The central idea is that powers should feel like actual manipulation of physical elements rather than conventional spell casting, where pressing a button simply triggers a predefined attack and animation.

Combat should be:

- Dynamic and responsive.
- Physics-driven.
- Creative and skill-based.
- Highly interactive with the environment.
- Capable of producing emergent gameplay.
- Easy to understand but difficult to master.

Players should be able to develop their own fighting techniques by combining fundamental abilities in different ways.

## 2. Reference Video and Gameplay Inspiration

Reference video:
https://www.youtube.com/watch?v=863RiE3EwVM

The kind of gameplay I want to achieve includes:

- Pulling rocks and other materials directly out of the ground.
- Levitating and manipulating objects before launching them.
- Controlling the direction, position, trajectory, and speed of elemental objects.
- Raising physical walls from the ground to defend against incoming attacks.
- Creating pillars, spikes, and other structures by manipulating the environment.
- Generating and controlling continuous streams of elemental material.
- Redirecting attacks instead of simply blocking or dodging them.
- Using elemental powers to enhance character movement.
- Having terrain and physical objects change throughout the fight.
- Having elemental attacks physically collide and interact with each other.

I particularly want to avoid a system where all abilities are simply predefined projectiles with different appearances, damage values, and cooldowns.

## 3. Core Gameplay Philosophy

### Dynamic Elemental Manipulation

Whenever appropriate, elemental abilities should involve a combination of fundamental actions:

- **Gather or generate:** Extract or generate elemental material.
- **Manipulate:** Control its position, movement, shape, direction, or intensity.
- **Accumulate:** Increase the amount of material or energy involved.
- **Release:** Launch or release the material or energy.
- **Maintain:** Sustain an elemental effect over time.
- **Redirect:** Modify the trajectory of an existing attack or object.
- **Defend:** Intercept, absorb, redirect, or counter incoming attacks.
- **Transform:** Change the shape or physical properties of elemental material.

For example, instead of instantly shooting a rock when pressing a button, an earth user could pull a rock out of the ground, hold it in the air, reposition it, accelerate it, and then launch it toward an opponent.

A water user could continuously control a stream of water, changing its direction even after initiating an attack.

A fire user could maintain a continuous flame and control its intensity and direction in real time.

An air user could continuously apply forces to characters and physical objects.

Not every ability needs to use all these stages. Each element should have its own natural method of manipulation.

### Physics-Based Combat

Whenever reasonable, combat outcomes should depend on physical properties and player actions, such as:

- Mass.
- Velocity.
- Momentum.
- Applied force.
- Direction.
- Pressure.
- Temperature.
- Point of impact.
- Distance from the target.
- Collisions with other objects and abilities.
- The positioning and movement of both players.

Attacks should be capable of producing knockback, intercepting other attacks, damaging structures, and modifying the battlefield.

The physics do not need to be perfectly realistic. Gameplay responsiveness, performance, and enjoyment should take priority.

### Abilities as Tools

Abilities should be designed as tools that players can use creatively, rather than actions with a single predetermined purpose.

For example:

- A rock can be a projectile, a shield, or a physical obstacle.
- A wall can provide cover, trap an opponent, or supply material for another attack.
- Water can attack, defend, extinguish fire, or alter the terrain.
- Fire can damage opponents, control space, or propel the player.
- Air can attack, redirect projectiles, or enhance mobility.

The player should decide how to use an ability depending on the situation.

### Environmental Interaction

The environment should be an active component of combat rather than a static background.

Elemental powers should be capable of changing the physical state of the battlefield.

Environmental changes may include:

- Extracted rocks leaving cavities in the ground.
- Newly created walls, pillars, and obstacles.
- Destruction and fragmentation of physical structures.
- Water accumulating or dispersing across surfaces.
- Frozen surfaces and ice structures.
- Burning objects and heated areas.
- Steam, dust, smoke, and other temporary environmental effects.
- Physical objects being displaced by elemental forces.

Environmental changes should persist for a reasonable amount of time where appropriate.

Simplified representations are acceptable, provided they meaningfully affect gameplay and are not purely visual effects.

## 4. Elemental Magic Systems

Each element should feel fundamentally different to control.

Avoid designing four equivalent sets of projectiles, shields, and special attacks. Instead, each element should have its own physical properties, behavior, advantages, limitations, and methods of manipulation.

---

## 4.1 Earth — Solid Matter and Structural Manipulation

### Core Identity

Earth magic revolves around manipulating solid material, mass, momentum, and physical structures.

Earth users are particularly effective at controlling the battlefield, constructing defenses, delivering heavy physical impacts, and reshaping their surroundings.

Earth should feel powerful, heavy, physical, and deliberate.

### Fundamental Properties

- Earth material has mass, volume, and structural durability.
- Larger objects require more effort to manipulate.
- Objects can retain momentum after being released.
- Structures can persist independently of the player who created them.
- Earth objects can collide with each other and with the environment.
- Powerful impacts can cause destruction and fragmentation.
- Earth can be extracted from suitable environmental surfaces.
- Previously manipulated earth can potentially be reused.

### Rock Extraction and Manipulation

The player can extract rocks from the ground or take control of existing earth objects.

- Rocks visibly emerge from the ground.
- Extracting material can leave cavities or visible terrain changes.
- The player can levitate and reposition rocks.
- Rocks can be moved around the player or held at a distance.
- The player can accelerate and release rocks in a chosen direction.
- Released rocks are affected by gravity and collisions.
- Impact damage and knockback can depend on mass and velocity.
- Multiple rocks could eventually be controlled simultaneously.
- Rocks can potentially be caught, recovered, or redirected.

A levitating rock could also intercept incoming attacks.

### Earth Walls

The player can raise walls directly from the ground.

- Walls emerge progressively from the surface.
- The player can control their placement and potentially their orientation, height, and width.
- Walls become real physical obstacles.
- They block characters and incoming attacks.
- They provide cover and can restrict enemy movement.
- They can be damaged, destroyed, or fragmented.
- Fragments may become material for additional earth manipulation.

### Earth Pillars and Ground Spikes

The player can cause solid structures to rapidly emerge from targeted ground locations.

- Pillars can lift, damage, or knock back characters.
- Spikes can be used as offensive attacks.
- Structures can emerge underneath the player to provide elevation.
- Multiple pillars can create platforms, barriers, or pathways.
- Structures can intercept projectiles.
- Pillars remain physically present after creation.

### Advanced Earth Manipulation

Potential future abilities include:

- **Earth armor:** Surround the character with protective solid material at the cost of mobility.
- **Ground wave:** Create a traveling disturbance that raises or displaces sections of terrain.
- **Earth cage:** Raise multiple structures around an opponent to restrict movement.
- **Rock fragmentation:** Break a large object into several smaller projectiles.
- **Earth platform:** Create or manipulate platforms for traversal.
- **Ground displacement:** Move sections of earth to disrupt an opponent's balance.
- **Earth hands:** Construct temporary articulated shapes capable of grabbing or pushing objects.

### Natural Strengths

- Strong physical defenses.
- Persistent environmental modifications.
- High-impact attacks.
- Battlefield and movement control.
- Ability to reuse physical material.

### Natural Limitations

- Large objects are relatively difficult to accelerate.
- Heavy manipulation requires more energy.
- Many abilities depend on available solid material.
- Structures can obstruct the earth user's own movement.
- Heavy attacks may be easier to anticipate.

---

## 4.2 Fire — Heat, Energy and Combustion Manipulation

### Core Identity

Fire magic revolves around generating and controlling heat, flames, combustion, and energetic bursts.

Unlike earth, fire is not primarily concerned with manipulating persistent physical objects. Instead, it focuses on the continuous generation, direction, concentration, and release of energy.

Fire should feel aggressive, fast, explosive, and energetic.

### Fundamental Properties

- Fire can be generated directly by the player.
- Fire can spread to suitable combustible materials.
- Flames can be sustained, concentrated, dispersed, or extinguished.
- Fire intensity can vary continuously.
- Heat can accumulate over time.
- Larger and more intense flames require more energy.
- Fire can be influenced by airflow and environmental conditions.
- Fire can remain active after being released when appropriate.

### Fireball Generation and Manipulation

The player can generate concentrated masses of flame.

- Fireballs can grow while being charged.
- The player can aim and release them.
- Size, intensity, speed, and energy cost can vary.
- Fireballs can disperse or explode upon impact.
- Heat may damage nearby characters even without direct contact.
- Advanced fireballs could potentially be redirected during flight.
- Multiple smaller fireballs could be generated instead of one large attack.

### Continuous Flame Stream

The player can continuously emit a directional stream of fire.

- The player can adjust the direction of the stream while maintaining it.
- The intensity, width, and effective range can potentially be adjusted.
- Sustained contact causes damage and heat accumulation.
- The stream consumes energy continuously.
- Water or physical obstacles can interrupt the stream.
- Airflow can influence its direction or spread.

This ability should feel like controlling a continuous flow of energy rather than repeatedly firing projectiles.

### Fire Wave and Expanding Flame

The player can generate waves of fire that travel across the battlefield.

- Waves can spread in a chosen direction.
- They can cover a larger area than concentrated fireballs.
- They can ignite suitable surfaces.
- They can force opponents to reposition.
- Obstacles can interrupt or divide the wave.
- The player may trade attack concentration for area coverage.

### Fire Bursts and Explosions

The player can rapidly release accumulated energy.

- Bursts can produce damage and knockback.
- Explosions can affect multiple objects within an area.
- Powerful bursts may damage or fragment structures.
- The player can use short-range bursts to escape close combat.
- Larger explosions require more energy or preparation.

### Fire Propulsion

The player can use directional bursts of fire to enhance movement.

- Accelerate forward.
- Perform rapid evasive movements.
- Extend jumps.
- Change direction while airborne.
- Temporarily slow a fall.
- Potentially achieve limited sustained flight at a high energy cost.

Propulsion should arise from directional force rather than simply triggering a predefined movement animation.

### Fire-Based Defense

Fire does not necessarily need a conventional solid shield.

Instead, defensive techniques could include:

- A sustained flame barrier that discourages opponents from approaching.
- Concentrated bursts that disrupt incoming attacks.
- Rapid heating or vaporization of water attacks.
- Explosive force that redirects lightweight objects.
- Evasive propulsion.

Fire should provide defense through pressure, disruption, and mobility rather than behaving like earth walls.

### Advanced Fire Manipulation

Potential future abilities include:

- **Flame vortex:** Create a rotating region of fire.
- **Concentrated flame beam:** Focus energy into a narrow, high-intensity stream.
- **Persistent fire zones:** Ignite areas to restrict movement.
- **Heat accumulation:** Gradually overheat objects or structures.
- **Controlled ignition:** Ignite targeted combustible objects.
- **Delayed combustion:** Apply a temporary heat or ignition effect that triggers later.
- **Flame redirection:** Capture or redirect existing fire using elemental control.

### Natural Strengths

- Fast offensive capabilities.
- High sustained damage potential.
- Strong area denial.
- Rapid generation without requiring solid environmental material.
- Explosive and propulsion-based movement.
- Ability to maintain pressure on opponents.

### Natural Limitations

- Sustained fire requires continuous energy.
- Fire provides relatively little solid physical protection.
- Flames can be extinguished or dispersed.
- Intense attacks may rapidly exhaust the player.
- Fire can be difficult to control in unfavorable environmental conditions.

---

## 4.3 Water — Fluid Movement and State Manipulation

### Core Identity

Water magic revolves around controlling fluid material, redirecting momentum, manipulating flow, and potentially changing the physical state of water.

Water should be especially adaptable, allowing players to transition fluidly between offensive and defensive techniques without necessarily releasing and regenerating their element.

Water should feel smooth, flexible, continuous, and responsive.

### Fundamental Properties

- Water has a finite amount of controllable material.
- Water can flow, spread, merge, divide, and change shape.
- Water can retain momentum while remaining manipulable.
- Water can potentially be gathered again after an attack.
- Water can freeze into solid structures or vaporize into steam.
- Fluid movement can apply pressure and transfer momentum.
- Larger masses of water require more effort to control.
- Water can be gathered from environmental sources or supplied through a limited personal reserve.

### Water Gathering and Continuous Manipulation

The player can gather water from available sources.

- Water moves toward the player rather than appearing instantly.
- Gathered water can be held in floating masses or streams.
- The player can move water freely around their character.
- Water can be divided into multiple smaller masses.
- Multiple masses can be merged into a larger one.
- Dispersed water can potentially be recovered and reused.
- The amount of available water influences the scale of possible abilities.

Where practical, water should behave as a continuous manipulable material rather than a collection of unrelated spells.

### Water Stream

The player can direct a sustained stream of water.

- The player can continuously adjust its trajectory.
- The stream can apply pressure and knockback.
- Water can be redirected around obstacles.
- The player can vary its width, speed, and intensity.
- Concentrated streams can deliver stronger impacts.
- Wider streams can affect larger areas.

### Water Whip

The player can shape water into an elongated, flexible form.

- The whip can swing, curve, and change direction.
- Damage and knockback depend on movement and momentum.
- The player can potentially wrap water around objects or opponents.
- The whip can pull or displace lightweight objects.
- It can intercept projectiles or transition into other water formations.

The whip should remain responsive to player control while active.

### Water Projectile

The player can launch a portion of their controlled water.

- Projectiles can vary in size and speed.
- Water masses can disperse upon impact.
- The player may retain limited control over their trajectory.
- Projectiles can potentially be recovered after impact.
- Multiple projectiles can be formed from a larger water reserve.
- Larger water masses produce stronger pushing effects.

### Water Shield

The player can form a moving barrier of water.

- The shield can absorb, slow, or redirect incoming attacks.
- It can extinguish flames.
- It can move around the player.
- The player can transition the shield into an offensive stream or projectile.
- Strong impacts can disperse the shield.
- The amount of controlled water influences its defensive effectiveness.

Unlike an earth wall, the shield should feel flexible and dynamic.

### Ice Manipulation and State Changes

The player can potentially freeze controlled water.

- Water can become solid projectiles.
- Ice walls and pillars can be created.
- Ice platforms can provide elevation or traversal.
- Water on the ground can become slippery frozen surfaces.
- Ice structures can shatter under strong impacts.
- Ice can potentially be melted and returned to a manipulable liquid state.

Freezing water should create a meaningful gameplay trade-off: the player gains solid structure and rigidity but loses some of the flexibility of liquid manipulation.

### Water-Based Movement

Water can be used to enhance movement.

- Propel the player using directed water pressure.
- Create temporary ice ramps or platforms.
- Slide across frozen surfaces.
- Use water streams to push or carry the player.
- Cushion falls.
- Create waves that transport the player or other objects.

### Advanced Water Manipulation

Potential future abilities include:

- **Water vortex:** Create a rotating mass of water that pulls nearby objects inward.
- **Tidal wave:** Release a large moving mass of water across an area.
- **Water restraint:** Surround an opponent's limbs or body to restrict movement.
- **Projectile capture:** Absorb or redirect incoming objects using a moving mass of water.
- **Ice fragmentation:** Shatter ice into multiple physical projectiles.
- **Mist generation:** Create a cloud that reduces visibility.
- **Continuous transformation:** Transition between streams, shields, whips, and projectiles using the same controlled water.

### Natural Strengths

- Exceptional adaptability.
- Strong transitions between offense and defense.
- Ability to redirect momentum.
- Potential reuse of elemental material.
- Multiple physical states with different properties.
- Flexible battlefield and movement control.

### Natural Limitations

- Available water may be limited.
- Dispersed water may require time and energy to recover.
- Maintaining complex shapes requires continuous control.
- Liquid water provides less rigid protection than earth or ice.
- Heat can vaporize water and reduce the available reserve.

---

## 4.4 Air — Force, Pressure and Movement Manipulation

### Core Identity

Air magic revolves around controlling airflow, pressure, directional forces, and the movement of objects and characters.

Unlike earth and water, air is primarily manipulated through forces rather than discrete masses of visible material.

Air users should excel at mobility, evasion, displacement, projectile redirection, and controlling the movement of opponents.

Air should feel lightweight, fast, fluid, and highly responsive.

### Fundamental Properties

- Air is generally available throughout the environment.
- Air can apply continuous directional forces.
- Airflow can influence characters, objects, projectiles, and other elements.
- Air can be concentrated, dispersed, or circulated.
- Stronger pressure requires more energy.
- Air can create localized pressure differences.
- Air effects are generally temporary unless continuously maintained.
- Air should have relatively transparent visual effects, with visible distortions, particles, dust, or wind trails to communicate its behavior.

### Directional Air Blast

The player can generate a concentrated burst of air.

- Air blasts apply directional force.
- They can push opponents and physical objects.
- Intensity and effective range can vary.
- The player can produce narrow concentrated blasts or wider gusts.
- Air blasts can interrupt attacks and disrupt balance.
- Lightweight projectiles can be redirected.

Damage should primarily come from pressure, knockback, collisions, or secondary physical impacts rather than treating every gust as a conventional damaging projectile.

### Continuous Wind Stream

The player can sustain a directional airflow.

- The airflow can be redirected while active.
- It can continuously push objects or opponents.
- It can influence moving projectiles.
- It can affect flames, smoke, mist, dust, and water droplets.
- It consumes energy while maintained.
- The player can potentially vary its width and intensity.

### Air Vortex

The player can generate a rotating airflow around a targeted location.

- Nearby lightweight objects can be pulled toward or around the vortex.
- Opponents can experience movement resistance or displacement.
- Projectiles can have their trajectories altered.
- Dust, water droplets, and debris can circulate within it.
- The player can potentially move the vortex while maintaining it.
- Larger vortices require more energy.

### Air Barrier and Projectile Redirection

The player can generate airflow around themselves or at a targeted location.

- The airflow can deflect incoming projectiles.
- Lighter and slower projectiles are easier to redirect.
- Heavy or high-momentum objects require stronger forces.
- Flames can potentially be dispersed or redirected.
- The barrier can push nearby opponents away.
- The player may change the direction of deflection.

An air barrier should not behave like an invisible solid wall. Its effectiveness should depend on the forces it applies relative to the momentum of incoming objects.

### Air-Based Movement

Air should offer the most versatile movement capabilities of the four elements.

Potential movement techniques include:

- Directional dashes.
- Enhanced jumps.
- Midair acceleration.
- Changes in direction while airborne.
- Controlled falling.
- Gliding.
- Temporary hovering.
- Limited sustained flight.
- Rapid evasive maneuvers.
- Propulsion using downward or backward airflow.

Movement should arise from applying forces to the character whenever appropriate.

Air mobility should be useful both offensively and defensively.

### Pressure and Suction Manipulation

The player can create localized pressure differences.

- Pull objects toward a targeted location.
- Push objects away from an area.
- Interrupt an opponent's movement.
- Manipulate the trajectories of nearby objects.
- Gather lightweight environmental debris.
- Create sudden outward shockwaves.

These abilities should give air users control over positioning and movement without requiring direct control over other elemental materials.

### Advanced Air Manipulation

Potential future abilities include:

- **Tornado:** Generate a large rotating column of air.
- **Pressure blade:** Release a concentrated traveling pressure disturbance.
- **Radial shockwave:** Push surrounding characters and objects outward.
- **Air cushion:** Reduce falling damage or soften impacts.
- **Localized updraft:** Lift the player, opponents, or objects.
- **Counterflow:** Generate airflow opposing another moving attack.
- **Projectile acceleration:** Accelerate physical objects using sustained directional airflow.
- **Turbulence field:** Make movement and projectile trajectories less predictable within an area.

### Natural Strengths

- Exceptional mobility.
- Strong evasive capabilities.
- Projectile redirection.
- Control over positioning.
- Constant access to elemental material.
- Ability to influence several other elements.
- Strong disruption and displacement capabilities.

### Natural Limitations

- Limited persistent environmental structures.
- Heavy objects are difficult to displace.
- Sustained effects require continuous energy.
- Many attacks rely on positioning and secondary physical impacts.
- Air generally offers less direct protection than solid barriers.

---

## 5. Elemental Interactions

Different elements should interact through their physical properties rather than exclusively through predetermined elemental damage multipliers.

### Earth and Fire

- Earth walls can block flames.
- Fire can heat earth structures over time.
- Powerful explosions can fragment earth objects.
- Earth structures can restrict the spread of fire.
- Heated rocks could potentially become more dangerous projectiles.

### Earth and Water

- Water can slow or redirect moving earth objects.
- Earth structures can redirect or contain flowing water.
- Large volumes of water can potentially destabilize suitable earth materials.
- Water and loose earth can potentially produce mud.
- Ice and earth structures can physically collide.

### Earth and Air

- Air can redirect lightweight earth projectiles.
- Heavy rocks require considerably stronger airflow to displace.
- Air can lift and circulate dust or small fragments.
- Earth walls can interrupt airflow.
- Earth debris can become hazardous when caught in strong vortices.

### Fire and Water

- Water can extinguish fire.
- Sufficiently intense fire can vaporize water.
- Their interaction can create steam.
- Steam can reduce visibility and potentially apply pressure or heat effects.
- The outcome should depend on the relative intensity and amount of each element.

### Fire and Air

- Air can redirect flames.
- Airflow may intensify combustion under suitable conditions.
- Strong gusts can disperse or extinguish flames.
- Vortices can potentially concentrate or spread fire.
- Fire-generated heat can influence airflow.

### Water and Air

- Air can redirect streams and water projectiles.
- Strong airflow can disperse water into droplets or mist.
- Water can be carried by vortices.
- Air can influence the movement of steam and mist.
- Large masses of water resist displacement more strongly.

### Same-Element Interactions

- Earth objects can collide, obstruct, or fragment each other.
- Water masses can merge, disperse, or exchange momentum.
- Fire streams can combine, compete, or disperse.
- Airflows can reinforce, oppose, or redirect each other.

### Ownership and Counter-Manipulation

An interesting future mechanic would be allowing players to interact with elemental material generated or manipulated by other players.

For example:

- An earth user may attempt to stop or take control of an incoming rock.
- A water user may redirect water launched by another water user.
- A fire user may redirect existing flames.
- An air user may generate opposing airflow.

Elemental material should not necessarily belong permanently to the character who created it.

Contested manipulation could depend on distance, available energy, applied force, timing, and other gameplay factors.

## 6. Ability Control and Skill Expression

The control system should support more than activating fixed abilities.

Where appropriate, players should be able to control:

- Target position.
- Direction.
- Intensity.
- Size.
- Duration.
- Release timing.
- Trajectory.
- Shape.
- Number of controlled objects.
- Distance from the character.

Possible control interactions include:

- Pressing a button to initiate an ability.
- Holding a button to maintain or charge it.
- Moving the mouse to manipulate or aim.
- Releasing a button to launch material or energy.
- Adjusting the distance or intensity of manipulation.
- Canceling or redirecting an active ability.
- Transitioning between compatible elemental forms.

The exact control scheme is left to the implementation agent.

The controls should be accessible for beginners while allowing experienced players to develop more advanced techniques.

## 7. Power Management and Balance

The magic system should eventually support resource and energy management.

The cost of an ability could depend on:

- Amount or mass of controlled material.
- Applied force.
- Acceleration.
- Attack intensity.
- Duration of sustained manipulation.
- Size of the affected area.
- Number of simultaneously controlled objects.
- Complexity of the elemental formation.
- Energy required for physical state changes.

Different elements may have different resource considerations.

- **Earth:** Available solid material, manipulated mass, and applied force.
- **Fire:** Energy generation, intensity, and sustained output.
- **Water:** Available water volume, manipulation effort, and state changes.
- **Air:** Applied force, pressure, affected volume, and sustained output.

Elements should be balanced through their mechanics and natural limitations rather than being artificially forced to have identical abilities.

Keep resource management simple for the first prototype.
