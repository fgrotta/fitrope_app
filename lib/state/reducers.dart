import 'package:fitrope_app/state/actions.dart';
import 'package:fitrope_app/state/state.dart';

AppState appReducer(AppState state, dynamic action) {
  if (action is SetUserAction) return state.withUser(action.user);
  if (action is StartLoadingAction) return state.withLoading(true);
  if (action is FinishLoadingAction) return state.withLoading(false);

  if (action is SetAllCoursesAction) {
    return AppState(
        user: state.user,
        isLoading: state.isLoading,
        allCourses: action.courses);
  }

  return state;
}
