import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'route_names.dart';
import '../../providers/auth_provider.dart';
import '../../screens/splash/splash_screen.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/auth/otp_verification_screen.dart';
import '../../screens/auth/signup_screen.dart';
import '../../screens/auth/email_otp_verification_screen.dart';
import '../../screens/auth/forgot_password_screen.dart';
import '../../screens/auth/reset_password_otp_screen.dart';
import '../../screens/auth/reset_password_screen.dart';
import '../../screens/profile/who_is_watching_screen.dart';
import '../../screens/profile/profile_screen.dart';
import '../../screens/shell/main_app_shell.dart';
import '../../screens/home/home_screen_feed.dart';
import '../../screens/details/movie_detail_screen.dart';
import '../../screens/player/video_player_screen.dart';
import '../../models/media_item.dart';
import '../../screens/explore/live_tv_screen.dart';
import '../../screens/search/search_screen.dart';
import '../../core/utils/subscription_access.dart';
import '../../screens/placeholders/downloads_screen.dart';
import '../../screens/subscription/subscription_plans_screen.dart';
import '../../screens/admin/admin_portal_screen.dart';

// Navigator Keys for Root & Shell Branches
final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'rootNav');
final GlobalKey<NavigatorState> shellHomeKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellHome');
final GlobalKey<NavigatorState> shellSearchKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellSearch');
final GlobalKey<NavigatorState> shellExploreKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellExplore');
final GlobalKey<NavigatorState> shellDownloadsKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellDownloads');
final GlobalKey<NavigatorState> shellProfileKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellProfile');

class AppRouter {
  /// Preserves the deep-link URL requested on browser refresh (e.g. `/home`,
  /// `/profile`, `/subscribe`, `/movie/:id`) until `restoreSession()` completes.
  static String? pendingLocation;

  static final GoRouter router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: RouteNames.splash,
    debugLogDiagnostics: true,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      const publicPrefixes = [
        RouteNames.splash,
        RouteNames.login,
        RouteNames.signup,
        RouteNames.forgotPassword,
        RouteNames.resetPassword,
        RouteNames.admin,
      ];
      if (publicPrefixes.any((p) => loc.startsWith(p))) {
        return null;
      }

      try {
        final auth = Provider.of<AuthProvider>(context, listen: false);
        if (!auth.isAuthenticated) {
          // On browser refresh / cold start on an authenticated route,
          // restore persisted tokens via SplashScreen instead of bouncing to /login.
          if (!auth.sessionRestored) {
            pendingLocation = state.uri.toString();
            return RouteNames.splash;
          }
          return RouteNames.login;
        }
      } catch (_) {}
      return null;
    },
    routes: [
      // 1. Splash Screen
      GoRoute(
        path: RouteNames.splash,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SplashScreen(),
      ),

      // 2. Auth Flow: Login, Signup, OTP & Password Reset
      GoRoute(
        path: RouteNames.login,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const LoginScreen(),
        routes: [
          GoRoute(
            path: 'verify',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => const OtpVerificationScreen(),
          ),
        ],
      ),
      GoRoute(
        path: RouteNames.signup,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SignupScreen(),
        routes: [
          GoRoute(
            path: 'verify',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => EmailOtpVerificationScreen(
              email: state.extra is String ? state.extra as String : null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: RouteNames.forgotPassword,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ForgotPasswordScreen(),
        routes: [
          GoRoute(
            path: 'verify',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => ResetPasswordOtpScreen(
              email: state.extra is String ? state.extra as String : null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: RouteNames.resetPassword,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => ResetPasswordScreen(
          email: state.extra is String ? state.extra as String : null,
        ),
      ),

      // 3. Profile Selection: "Who's Watching?"
      GoRoute(
        path: RouteNames.whoIsWatching,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const WhoIsWatchingScreen(),
      ),

      // 4. Movie / Series Details Screen (Full-Screen Overlay above Bottom Dock)
      GoRoute(
        path: RouteNames.movieDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final item = state.extra is Movie ? state.extra as Movie : null;
          final movieId = state.pathParameters['id'];
          return MovieDetailScreen(
            item: item,
            movieId: movieId,
            onPlayPressed: (movie) {
              context.push(RouteNames.player, extra: movie);
            },
          );
        },
      ),

      // 5. Video Player Screen (Member 1 - Full-Screen Overlay above Bottom Dock)
      GoRoute(
        path: RouteNames.player,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          if (state.extra is PlayerLaunchArgs) {
            final args = state.extra as PlayerLaunchArgs;
            return VideoPlayerScreen(
              movieId: args.movieId,
              playlist: args.playlist,
              initialPlaylistIndex: args.initialIndex,
            );
          }
          if (state.extra is Movie) {
            final movie = state.extra as Movie;
            final auth = Provider.of<AuthProvider>(context, listen: false);
            if (!SubscriptionAccess.canWatch(movie, isVip: auth.isVip)) {
              return SubscriptionPlansScreen(reasonTitle: movie.title);
            }
            final resolvedStreamUrl =
                (movie.videoUrl != null && movie.videoUrl!.trim().isNotEmpty)
                    ? movie.videoUrl!.trim()
                    : 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
            return VideoPlayerScreen(
              movieId: movie.id,
              streamUrl: resolvedStreamUrl,
              title: movie.title,
              subtitle:
                  '${movie.year} • ${movie.rating} • ${movie.genres.isNotEmpty ? movie.genres.first : 'Action'}',
              thumbnailUrl: movie.backdropUrl.isNotEmpty
                  ? movie.backdropUrl
                  : movie.posterUrl,
            );
          }
          return const VideoPlayerScreen();
        },
      ),

      // Subscription & Razorpay Plans Screen
      GoRoute(
        path: RouteNames.subscribe,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => SubscriptionPlansScreen(
          reasonTitle: state.extra is String ? state.extra as String : null,
        ),
      ),

      // Admin Portal (Protected /admin route)
      GoRoute(
        path: RouteNames.admin,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AdminPortalScreen(),
      ),

      // 6. Main App Shell with StatefulShellRoute for Bottom Dock
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainAppShell(navigationShell: navigationShell);
        },
        branches: [
          // Branch 0: Home Tab (Member 2 Feed)
          StatefulShellBranch(
            navigatorKey: shellHomeKey,
            routes: [
              GoRoute(
                path: RouteNames.home,
                builder: (context, state) => HomeScreenFeed(
                  showAppBar: false,
                  onMovieSelected: (movie) {
                    context.push('/movie/${movie.id}', extra: movie);
                  },
                  onPlayMovie: (movie) {
                    context.push(RouteNames.player, extra: movie);
                  },
                ),
              ),
            ],
          ),

          // Branch 1: Catalog Search Tab
          StatefulShellBranch(
            navigatorKey: shellSearchKey,
            routes: [
              GoRoute(
                path: RouteNames.search,
                builder: (context, state) => const SearchScreen(),
              ),
            ],
          ),

          // Branch 2: Live TV & Channels (Sports / Explore Tab)
          StatefulShellBranch(
            navigatorKey: shellExploreKey,
            routes: [
              GoRoute(
                path: RouteNames.explore,
                builder: (context, state) => const LiveTvScreen(),
              ),
            ],
          ),

          // Branch 3: Downloads / Library Tab
          StatefulShellBranch(
            navigatorKey: shellDownloadsKey,
            routes: [
              GoRoute(
                path: RouteNames.downloads,
                builder: (context, state) => const DownloadsScreen(),
              ),
            ],
          ),

          // Branch 4: Profile & Settings Tab
          StatefulShellBranch(
            navigatorKey: shellProfileKey,
            routes: [
              GoRoute(
                path: RouteNames.profile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
